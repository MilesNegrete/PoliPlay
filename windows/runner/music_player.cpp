#include "music_player.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Storage.h>
#include <winrt/Windows.Storage.Streams.h>
#include <vector>
#include <winrt/Windows.Storage.FileProperties.h>
#include <winrt/Windows.Media.h>
#include <winrt/Windows.Media.Audio.h>
#include <winrt/Windows.Media.Devices.h>
#include <winrt/Windows.Media.Core.h>
#include <winrt/Windows.Media.Playback.h>

#include <atomic>
#include <chrono>

namespace {
using flutter::EncodableMap;
using Value = flutter::EncodableValue;
using namespace winrt::Windows::Media::Playback;
using namespace std::chrono;

using winrt::Windows::Media::Devices::MediaDevice;
enum Event : WPARAM { Refresh, Next, Previous, Interrupt, Play, Pause };

// WinRT resumes on the Flutter platform apartment to deliver the reply.
winrt::fire_and_forget ReadTags(std::string path,
                                std::unique_ptr<flutter::MethodResult<Value>> result) {
  EncodableMap tags;
  try {
    auto file = co_await winrt::Windows::Storage::StorageFile::GetFileFromPathAsync(
        winrt::to_hstring(path));
    auto music = co_await file.Properties().GetMusicPropertiesAsync();
    tags[Value("duration")] = Value(duration_cast<milliseconds>(music.Duration()).count());
    tags[Value("title")] = Value(winrt::to_string(music.Title()));
    tags[Value("artist")] = Value(winrt::to_string(music.Artist()));
    tags[Value("album")] = Value(winrt::to_string(music.Album()));
    tags[Value("track")] = Value(static_cast<int64_t>(music.TrackNumber()));
  } catch (const winrt::hresult_error&) {
    // Files without a property handler still belong in the library.
  }
  result->Success(Value(tags));
}

winrt::fire_and_forget ReadArtwork(
    std::string path, std::unique_ptr<flutter::MethodResult<Value>> result) {
  using namespace winrt::Windows::Storage;
  using namespace winrt::Windows::Storage::FileProperties;
  EncodableMap artwork;
  try {
    auto file = co_await StorageFile::GetFileFromPathAsync(winrt::to_hstring(path));
    auto thumbnail = co_await file.GetThumbnailAsync(ThumbnailMode::SingleItem, 384);
    if (thumbnail && thumbnail.Type() == ThumbnailType::Image &&
        thumbnail.Size() > 0 && thumbnail.Size() <= 4194304) {
      Streams::DataReader reader(thumbnail.GetInputStreamAt(0));
      auto length = co_await reader.LoadAsync(static_cast<uint32_t>(thumbnail.Size()));
      std::vector<uint8_t> bytes(length);
      reader.ReadBytes(bytes);
      artwork[Value("bytes")] = Value(std::move(bytes));
    }
  } catch (const winrt::hresult_error&) {
    // The system has no thumbnail provider for some media formats.
  }
  result->Success(Value(artwork));
}

class MusicPlayer {
 public:
  explicit MusicPlayer(HWND window) : window_(window) {}
  ~MusicPlayer() { Stop(); }

  void Handle(const flutter::MethodCall<Value>& call,
              std::unique_ptr<flutter::MethodResult<Value>> result) {
    const auto& method = call.method_name();
    const auto* args = call.arguments()
                           ? std::get_if<EncodableMap>(call.arguments())
                           : nullptr;
    try {
      if (method == "artwork" && args) {
        ReadArtwork(std::get<std::string>(args->at(Value("path"))), std::move(result));
        return;
      }
      if (method == "tags" && args) {
        ReadTags(std::get<std::string>(args->at(Value("path"))), std::move(result));
        return;
      }
      if (method == "open" && args) {
        const auto& path = std::get<std::string>(args->at(Value("path")));
        if (!player_ || path != path_ || failed_->load()) {
          Open(path, *args);
        } else {
          ApplySettings(player_, *args);
        }
        if (player_ && args->count(Value("speed"))) {
          player_.PlaybackSession().PlaybackRate(std::get<double>(args->at(Value("speed"))));
        }
      } else if (method == "speed" && player_ && args) {
        player_.PlaybackSession().PlaybackRate(std::get<double>(args->at(Value("speed"))));
      } else if (method == "settings" && args && player_) {
        ApplySettings(player_, *args);
      } else if (method == "stop") {
        Stop();
      } else if (method == "play" && player_) {
        if (ended_->exchange(false)) player_.PlaybackSession().Position(0ms);
        player_.Play();
      } else if (method == "pause" && player_) {
        player_.Pause();
      } else if (method == "seek" && player_ && args) {
        player_.PlaybackSession().Position(
            milliseconds(args->at(Value("position")).LongValue()));
        ended_->store(false);
      } else if (method != "state") {
        result->NotImplemented();
        return;
      }
      result->Success(State());
    } catch (const winrt::hresult_error& error) {
      result->Error("music_playback", winrt::to_string(error.message()));
    }
  }

 private:
  static void ApplySettings(const MediaPlayer& player, const EncodableMap& args) {
    player.Volume(std::get<double>(args.at(Value("volume"))));
    player.IsMuted(std::get<bool>(args.at(Value("muted"))));
    player.IsLoopingEnabled(std::get<bool>(args.at(Value("loop"))));
  }

  void Open(const std::string& path, const EncodableMap& args) {
    Stop();

    // Events run on worker threads and can arrive after a track is replaced.
    auto failed = std::make_shared<std::atomic_bool>(false);
    auto ended = std::make_shared<std::atomic_bool>(false);
    MediaPlayer player;
    ApplySettings(player, args);
    const HWND window = window_;
    player.PlaybackSession().PlaybackStateChanged([window](auto&&, auto&&) {
      PostMessage(window, kMusicEvent, Refresh, 0);
    });
    player.MediaFailed([failed, window](auto&&, auto&&) {
      failed->store(true);
      PostMessage(window, kMusicEvent, Refresh, 0);
    });
    player.MediaEnded([ended, window](const MediaPlayer& sender, auto&&) {
      if (!sender.IsLoopingEnabled()) {
        ended->store(true);
        PostMessage(window, kMusicEvent, Refresh, 0);
      }
    });
    try {
      auto commands = player.CommandManager();
      commands.NextBehavior().EnablingRule(MediaCommandEnablingRule::Always);
      commands.PreviousBehavior().EnablingRule(MediaCommandEnablingRule::Always);
      commands.NextReceived([window](auto&&, auto&& args) {
        args.Handled(true);
        PostMessage(window, kMusicEvent, Next, 0);
      });
      commands.PreviousReceived([window](auto&&, auto&& args) {
        args.Handled(true);
        PostMessage(window, kMusicEvent, Previous, 0);
      });
      commands.PlayReceived([window](auto&&, auto&& args) {
        args.Handled(true);
        PostMessage(window, kMusicEvent, Play, 0);
      });
      commands.PauseReceived([window](auto&&, auto&& args) {
        args.Handled(true);
        PostMessage(window, kMusicEvent, Pause, 0);
      });
    } catch (const winrt::hresult_error&) {
      // Transport controls may be unavailable in a remote Windows session.
    }
    try {
      device_change_ = MediaDevice::DefaultAudioRenderDeviceChanged(
          winrt::auto_revoke, [window](auto&&, auto&&) {
            PostMessage(window, kMusicEvent, Interrupt, 0);
          });
      player.AudioStateMonitor().SoundLevelChanged([window](auto&& monitor, auto&&) {
        if (monitor.SoundLevel() == winrt::Windows::Media::SoundLevel::Muted) {
          PostMessage(window, kMusicEvent, Interrupt, 0);
        }
      });
    } catch (const winrt::hresult_error&) {
      // Older Windows versions may not expose an audio state monitor.
    }
    const auto resume = args.find(Value("restore"));
    const bool paused = resume != args.end() && std::get<bool>(resume->second);
    const auto text = [&args](const char* key) {
      const auto it = args.find(Value(key));
      return it == args.end() ? winrt::hstring{} :
          winrt::to_hstring(std::get<std::string>(it->second));
    };
    Load(player, winrt::to_hstring(path), failed, paused, window,
         text("title"), text("artist"), text("album"));
    player_ = player;
    path_ = path;
    failed_ = failed;
    ended_ = ended;
  }

  static winrt::fire_and_forget Load(MediaPlayer player, winrt::hstring path,
                                     std::shared_ptr<std::atomic_bool> failed,
                                     bool paused, HWND window, winrt::hstring title,
                                     winrt::hstring artist, winrt::hstring album) {
    try {
      auto file = co_await winrt::Windows::Storage::StorageFile::GetFileFromPathAsync(path);
      MediaPlaybackItem item(winrt::Windows::Media::Core::MediaSource::CreateFromStorageFile(file));
      auto display = item.GetDisplayProperties();
      display.Type(winrt::Windows::Media::MediaPlaybackType::Music);
      display.MusicProperties().Title(title);
      display.MusicProperties().Artist(artist);
      display.MusicProperties().AlbumTitle(album);
      item.ApplyDisplayProperties(display);
      player.Source(item);
      if (!paused) player.Play();
    } catch (const winrt::hresult_error&) {
      failed->store(true);
      PostMessage(window, kMusicEvent, Refresh, 0);
    }
  }

  void Stop() {
    if (player_) {
      device_change_.revoke();
      player_.Close();
      player_ = nullptr;
    }
  }

  Value State() const {
    if (!player_) return Value(EncodableMap{});
    EncodableMap state{{Value("path"), Value(path_)}};
    state[Value("volume")] = Value(player_.Volume());
    state[Value("muted")] = Value(player_.IsMuted());
    state[Value("loop")] = Value(player_.IsLoopingEnabled());
    if (failed_->load()) {
      state[Value("error")] = Value("Check the file and its Windows codec support.");
      return Value(state);
    }
    const auto session = player_.PlaybackSession();
    const auto status = session.PlaybackState();
    state[Value("ended")] = Value(ended_->load());
    state[Value("playing")] = Value(status == MediaPlaybackState::Playing);
    state[Value("loading")] = Value(status == MediaPlaybackState::None ||
                                    status == MediaPlaybackState::Opening ||
                                    status == MediaPlaybackState::Buffering);
    state[Value("position")] = Value(duration_cast<milliseconds>(session.Position()).count());
    state[Value("duration")] = Value(duration_cast<milliseconds>(session.NaturalDuration()).count());
    state[Value("seekable")] = Value(session.CanSeek());
    return Value(state);
  }

  HWND window_;
  MediaDevice::DefaultAudioRenderDeviceChanged_revoker device_change_;
  MediaPlayer player_{nullptr};
  std::string path_;
  std::shared_ptr<std::atomic_bool> failed_;
  std::shared_ptr<std::atomic_bool> ended_;
};
}  // namespace

void DispatchMusicEvent(flutter::BinaryMessenger* messenger, WPARAM event) {
  static constexpr const char* names[] = {"refresh", "next", "previous", "interrupt", "play", "pause"};
  if (event >= std::size(names)) return;
  flutter::MethodChannel<Value> channel(messenger, "poliplay/windows_music",
                                       &flutter::StandardMethodCodec::GetInstance());
  channel.InvokeMethod(names[event], nullptr);
}

void RegisterMusicPlayer(flutter::BinaryMessenger* messenger, HWND window) {
  flutter::MethodChannel<Value> channel(messenger, "poliplay/windows_music",
                                       &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler(
      [player = std::make_shared<MusicPlayer>(window)](const auto& call, auto result) {
        player->Handle(call, std::move(result));
      });
}
