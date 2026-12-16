# EPUB frame checks

The original performance.json is a binary Perfetto trace. Decoding complete
TrackEvent packets gives 2,243 Frame starts, 1,805 BUILD starts and 2,243
each of LAYOUT and PAINT over about 75 seconds. The last packet is incomplete.
These are pipeline events across the app. The trace does not identify idle
reading intervals or prove that Galley repainted the page on every frame.

Galley 0.2.2 already isolates individual pages and reuses pictures. Keep
pagination, prefetch and cache invalidation with Galley. PoliPlay retains
the viewport widget and isolates its paint from the controls. Only changes
to visible values notify the overlay and footer. Font drags preview the
size in the sheet and commit on release.

## Reproduce

Run `flutter test`. The small synthetic EPUB uses repeated text to guarantee
multiple pages. The live binding pumps through transitions, then stops
pumping and checks that no frame was requested for 600 ms. This covers the
450 ms position-save debounce. The test exercises the Flutter scheduler,
not GPU timing or physical display refresh.

For a device comparison, run `flutter run --profile` on the same device
and EPUB before and after. In DevTools Performance, capture separate
intervals for opening, 10 seconds idle after pagination, a settings button
animation, a font drag and ten page turns. Compare UI and raster frame
times against the display interval. In a separate diagnostic run enable
build, layout and paint tracking. Verify that idle reading has no recurring
reader frames, controls do not repaint page content, and page turns and
font changes update the text. Repeat after resizing and changing theme.
