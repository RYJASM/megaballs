# Mega Balls

Physics marble giveaways for streamers. Viewers on Twitch, Kick and YouTube type `!play`; up to 200,000 marbles
race, fight or drop; the winners screen hands names and prize codes to moderators.

The streamer guide that ships with the game is [dist/How to use.txt](dist/How%20to%20use.txt).

![Knockout race: 5,000 marbles pour down a neon-lit track at night, with player names over them and the leaders listed](docs/screenshots/knockout.jpg)
**Knockout race.** Gates shut behind the leaders and take out everyone else.

| | |
| --- | --- |
| ![Race: 20,000 marbles on a track above the sea at sunset](docs/screenshots/race.jpg)<br>**Race.** First marble to the finish. | ![Death match: marbles knock each other out in an arena with spinning bars](docs/screenshots/deathmatch.jpg)<br>**Death match.** The last marble rolling wins. |
| ![Plinko: marbles fall past pegs into numbered slots](docs/screenshots/plinko.jpg)<br>**Plinko.** The best slot wins. | ![Coin pusher: player coins pushed towards the edge over a bed of gold coins](docs/screenshots/coins.jpg)<br>**Coin pusher.** First coin over the edge. |
| ![Lobby: marbles drop in as viewers type !play](docs/screenshots/lobby.jpg)<br>**Lobby.** A marble drops in for every `!play`. | ![Winners screen: three marbles on a podium beside the winners list](docs/screenshots/winners.jpg)<br>**Winners.** Copy, send to Discord, or pass the prize on. |

## Run and build

The project uses Godot 4.7.2 (GDScript, Forward+). The commands below expect a copy of it in `.tools/godot`, which is not
in the repository.

### From a fresh clone

1. Download [Godot 4.7.2 for Windows](https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_win64.exe.zip)
   and unzip both exe files into `.tools/godot`.
2. Put an empty file named `._sc_` beside them. Godot then keeps its settings in that folder.
3. Run `source tools/dev.sh`, then `imp`. The first import can take a minute; `gd` then starts the game.
4. Only for `tools/release.sh`: open the project with `gd -e` and use Editor > Manage Export Templates to install the
   4.7.2 templates. Python 3 is needed for the zip.

All game assets are in the repository. The music samples (about 1.6 GB) are needed only to render the music again.

### Commands

```bash
source tools/dev.sh        # Git Bash; defines the helpers below
imp                        # import after changing assets or shaders
gd                         # run the game
bash tools/release.sh      # export, add the guide and licences, zip to build/
```

Any Godot 4.7.2 editor can also open `project.godot` directly.

## Tests

| Command | What it covers |
| --- | --- |
| `gd --headless res://tests/run_tests.tscn` | parsers, entry rules, win rules, ranking, results files, music choice and layers, name tags, 60 random tracks |
| `round --mode=0 --players=5000 --rule=top3 --speed=4` | plays a full round and audits the result against the event log |
| `round --mode=0 --players=5000 --speed=1 --stop=20 --taglog=1` | how long names stay up, how often they cover each other, and how often scenery blocks the camera |
| `round --mode=0 --players=50000 --dump=DIR --marks=3,8` then `python tools/crowding.py DIR/*.bin` | marbles in a pile are not sunk into each other |
| `round --mode=0 --shots=DIR --marks=5,15 --tour=40` | a picture from every camera at each mark, to look for bad angles |
| `round --startup=1` | a plain launch with no input: the menu has to appear on its own |
| `gd --audio-driver Dummy res://tests/sound_probe.tscn` | a knock gets quieter, later and duller with distance, and comes from the right side |
| `round --flow=1` | clicks through a whole session: lobby, round, codes, pass a winner, play again, menu |
| `python tests/mock_server.py 8765 &` then `gd --headless res://tests/mock_apis.tscn` | YouTube and Discord against a local mock |
| `gd --headless res://tests/chat_live.tscn -- --twitch=NAME --kick=NAME` | live connectors, read only |

Modes: 0 race, 1 death match, 2 plinko, 3 knockout race, 4 coin pusher.

## How it works

- `src/sim` GPU physics. Compute shaders step every marble at 240 Hz and write the draw calls, so marbles never
  pass through the CPU. The GPU also writes an append-only log of finishes and eliminations, and results are built
  from that log.
- `src/world` level generation. Each track is built from a seed, which is saved with the result.
- `src/chat` one file per platform, each on its own thread.
- `src/core` settings, player registry, win rules, saved results, and the sound mix (`sfx.gd`). The physics reports what
  the camera would hear: impact and rolling energy at three distances, plus the few loudest single knocks. Those knocks
  are placed in 3D; the rest drives crowd layers that swell and fade. All sounds are synthesised by `tools/make_sfx.py`.
  To hear or measure a round, add `--rec=FILE.wav` to `--autotest` and run `python tools/audio_report.py FILE.wav`.
- `src/core/music.gd` the music. A round track is two or three layers playing in step, and `_heat()` in `src/main.gd` says
  how tense the round is, which brings the layers in and out. The pieces are written as notes in `tools/music/tracks.py`
  and played on free sampled instruments (credits in `tools/licenses.gd`):

  ```bash
  python -I tools/music/fetch.py                   # once: about 1.6 GB of samples into .tools/instruments
  python tools/make_music.py --check               # look for wrong notes without rendering
  python tools/make_music.py race_downhill         # render one track; no name renders all, about 95 seconds
  python tools/music/verify.py pitch               # is every instrument in tune
  ```

  To add a track, write it in `tracks.py`, then list its title and scenes in `music.gd`.
- `src/render` materials, scenes, cameras, winner podium. `director.gd` picks shots that can see their subject: the track
  and other fixed scenery have simple colliders used only for these checks. `src/ui` all screens. Names over marbles are
  the `NameTags` class in `widgets.gd`; the GPU keeps reporting whichever marbles have a name up, so names do not flicker.
- `src/main.gd` the round itself.

## Credits

Environments and textures are from [Poly Haven](https://polyhaven.com) (CC0), the fonts are Barlow (OFL), and the music is
played on CC0 instruments plus the jRhodes3c electric piano by Jeff Learman (CC BY 4.0). The full notices, which must ship
with every build, are in [dist/Licenses.txt](dist/Licenses.txt).

## Things to know

- **Kick** has no documented way for a desktop app to read chat. `src/chat/kick_source.gd` uses the same anonymous
  service as the Kick website, and will need a change if Kick changes that service.
- **YouTube** needs an API key from each streamer. Google meters it, so chat is polled only while a lobby is open.
- **Signing.** The exe is unsigned, so Windows SmartScreen warns on first run. Sign it before a wide release.
- API keys, webhook and codes are stored encrypted in `%APPDATA%\Mega Balls`. This keeps them out of plain sight; it
  does not protect them from someone with access to the PC.
