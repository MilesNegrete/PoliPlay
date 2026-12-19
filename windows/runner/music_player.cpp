#include "music_player.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Storage.h>
#include <winrt/Windows.Media.Core.h>
#include <winrt/Windows.Media.Playback.h>

#include <atomic>
#include <chrono>

namespace {
using flutter::EncodableMap;
using Value = flutter::EncodableValue;
using namespace winrt::Windows::Media::Playback;
using namespace std::chrono;

class MusicPlayer {
 public:
  ~MusicPlayer() { Stop(); }

  void Handle(const flutter::MethodCall<Value>& call,
              std::unique_ptr<flutter::MethodResult<Value>> result) {
    const auto& method = call.method_name();
    const auto* args = call.arguments()
                           ? std::get_if<EncodableMap>(call.arguments())
                           : nullptr;
    try {
      if (method == "open" && args) {
        const auto& path = std::get<std::string>(args->at(Value("path")));
        if (!player_ || path != path_ || failed_->load()) {
          Open(path);
        }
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
  void Open(const std::string& path) {
    Stop();

    // Events run on worker threads and can arrive after a track is replaced.
    auto failed = std::make_shared<std::atomic_bool>(false);
    auto ended = std::make_shared<std::atomic_bool>(false);
    MediaPlayer player;
    player.MediaFailed([failed](auto&&, auto&&) { failed->store(true); });
    player.MediaEnded([ended](auto&&, auto&&) { ended->store(true); });
    Load(player, winrt::to_hstring(path), failed);
    player_ = player;
    path_ = path;
    failed_ = failed;
    ended_ = ended;
  }

  static winrt::fire_and_forget Load(MediaPlayer player, winrt::hstring path,
                                     std::shared_ptr<std::atomic_bool> failed) {
    try {
      auto file = co_await winrt::Windows::Storage::StorageFile::GetFileFromPathAsync(path);
      player.Source(winrt::Windows::Media::Core::MediaSource::CreateFromStorageFile(file));
      player.Play();
    } catch (const winrt::hresult_error&) {
      failed->store(true);
    }
  }

  void Stop() {
    if (player_) {
      player_.Close();
      player_ = nullptr;
    }
  }

  Value State() const {
    if (!player_) return Value(EncodableMap{});
    EncodableMap state{{Value("path"), Value(path_)}};
    if (failed_->load()) {
      state[Value("error")] = Value("Check the file and its Windows codec support.");
      return Value(state);
    }
    const auto session = player_.PlaybackSession();
    const auto status = session.PlaybackState();
    state[Value("playing")] = Value(status == MediaPlaybackState::Playing);
    state[Value("loading")] = Value(status == MediaPlaybackState::None ||
                                    status == MediaPlaybackState::Opening ||
                                    status == MediaPlaybackState::Buffering);
    state[Value("position")] = Value(duration_cast<milliseconds>(session.Position()).count());
    state[Value("duration")] = Value(duration_cast<milliseconds>(session.NaturalDuration()).count());
    state[Value("seekable")] = Value(session.CanSeek());
    return Value(state);
  }

  MediaPlayer player_{nullptr};
  std::string path_;
  std::shared_ptr<std::atomic_bool> failed_;
  std::shared_ptr<std::atomic_bool> ended_;
};
}  // namespace

void RegisterMusicPlayer(flutter::BinaryMessenger* messenger) {
  flutter::MethodChannel<Value> channel(messenger, "poliplay/windows_music",
                                       &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler(
      [player = std::make_shared<MusicPlayer>()](const auto& call, auto result) {
        player->Handle(call, std::move(result));
      });
}
