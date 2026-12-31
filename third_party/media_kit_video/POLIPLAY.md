# PoliPlay media_kit_video overlay

This directory is `media_kit_video` 2.0.1 with Linux playback patches.

Published 2.0.1 calls `mpv_render_context_render` without
`MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME`. On Linux that default waits for a
present-sync handshake media_kit never completes, so 24/30 fps video stalls
Flutter's raster thread and playback looks stuttery. Upstream merged the fix
in media-kit/media-kit#1440, but it is not in a pub.dev release yet.

Hardware and software Linux render paths both pass
`BLOCK_FOR_TARGET_TIME = 0`. Remove this overlay after a pub.dev release
includes that change.
