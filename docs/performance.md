# Performance

**These are provisional.** The game has only been measured on one machine, a MacBook Pro with an M3 Pro.
The PC figures are estimates until players confirm them. The Mac download also contains an Intel version, which
has only been started on an Apple computer pretending to be an Intel one, never on a real Intel Mac.

Measured with 2.0.0 on the M3 Pro, High at 1080p, by day, on autodrive:

| | City | Forest |
|---|---|---|
| Average, frames per second | 72 | 67 |
| Slowest 1% | 48 | 55 |

A rainy night in a city centre is the hardest case, and has not been measured yet. With "Keep the frame rate up" on (the
default), the game lowers the sharpness a little in heavy places to stay at your target.

## Measuring it yourself

```bash
tools/bench.sh "low medium high ultra" "1 5 7"
```

The first list is the presets and the second the starting places: 0 hills, 1 forest, 2 mountains, 3 desert,
4 coast, 5 farmland, 6 town, 7 city, 8 village, 9 race circuit, 10 airfield, 11 quarry. Each run drives itself
and prints the average, the slowest 1% and the longest frame. Close other heavy programs first.

To find out what a slow frame was doing, add `--spikes=25`, which lists every frame over 25 ms with the time
spent in physics, scripts and drawing. `--gaps=250` prints any pause longer than that as it happens.

## The first start

The first time the game runs on a computer, the graphics driver has to translate every shader for its own chip.
`game/ui/warm_up.gd` does this behind a progress screen, so it does not interrupt a drive later. The system keeps
the result, and later starts take a few seconds. If you add a built-in material with a new mix of options, run
`tools/art/list_materials.sh` so that it is prepared too.
