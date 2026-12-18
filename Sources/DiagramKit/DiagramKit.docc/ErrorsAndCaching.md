# Errors and caching

Show why a diagram didn't draw, and reuse what was drawn.

## Errors

Every engine reports the same ``DiagramError``:

- ``DiagramError/parse(_:)``: the engine rejected the source. The
  ``DiagramDiagnostic`` has the message and, when the engine names one, a
  1-based line and column and a UTF-16 offset into the caller's source, so an
  editor can mark the place.
- ``DiagramError/tooLong(limit:)``: the source exceeds the engine's maximum
  source length.
- ``DiagramError/invalidOptions(_:)``: an argument is invalid, such as an ID
  prefix or a chart size.
- ``DiagramError/engine(_:)``: the engine failed or timed out. This is the only
  transient case; ``DiagramError/isTransient`` is true and trying again may
  work.
- ``DiagramError/unsupportedLanguage(_:)``: no engine in the registry draws the
  language.

Cancellation is always `CancellationError`. Keep the source visible when a
diagram fails, so the reader loses nothing.

## Caching

Equal requests drawn by the same engine version give identical artwork, so a
``DiagramRequest`` is a cache key. Artwork and parse errors are cached; engine
failures aren't. ``DiagramRegistry/cached(_:)`` reads the caches without
drawing.

## Memory

``DiagramRegistry/prewarm(_:)`` starts engines ahead of the first diagram.
``DiagramRegistry/unload()`` releases every engine, for example under memory
pressure; the next diagram of a language starts its engine again.
