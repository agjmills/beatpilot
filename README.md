# Beatpilot

**Generative music that plays while you code.** Eight genres, real-time synthesis, optional sample blends. Your coding activity shapes what you hear — prompts, tool calls, file edits, and errors all influence the key, scale, energy, and melody.

Works with **Claude Code**, **GitHub Copilot CLI**, **Cursor**, **Codex**, **Aider**, and anything else that edits files.

Built entirely with Claude Code. It exists so you can vibe while you vibe.

https://github.com/user-attachments/assets/placeholder

## Quick start

### 1. Install ChucK (the audio engine)

```bash
# macOS
brew install chuck

# Linux
sudo apt install chuck

# Windows: use WSL (the scripts need bash)
```

### 2. Install Beatpilot

**Claude Code plugin (recommended):**
```
/plugin marketplace add agjmills/beatpilot
/plugin install beatpilot@agjmills
```

**Manual:**
```bash
git clone https://github.com/agjmills/beatpilot.git
cd beatpilot
./install.sh
```

### 3. (Optional) Install samples for better sound

In Claude Code:
```
/beatpilot:install-samples
```

Or from the terminal (if you cloned manually):
```bash
./install-samples.sh
```

Downloads CC0 drum samples from [Virtuosity Drums](https://github.com/sfzinstruments/virtuosity_drums) and the [Salamander Grand Piano V3](https://archive.org/details/SalamanderGrandPianoV3) (~74MB), then converts them for each genre. Engines automatically detect samples on load. Without samples, everything still works — pure synthesis, zero dependencies.

### 4. Code. Music plays.

That's it. Music starts when you start coding and fades out when you stop.

Above the prompt, the **play bar** shows the phrase as it moves, a **genre** dropdown and a **pause/play** button: click it, or press `ctrl+x tab` then `p`, when you need quiet in a hurry. Run `/beatpilot` to open the full player beside the chat: what's playing, the 16-bar phrase as it moves, the chords, which layers are in, and controls for genre, volume, pause and a new tune. The status line shows it too:

```
♪ lofi · E♭ dorian · ▮▮▯ · bar 9/16
```

## Genres

Switch with `/beatpilot:vibe <genre>` in Claude Code, or `./vibe.sh <genre>` from the terminal.

| Genre | BPM | Character |
|-------|-----|-----------|
| **techno** | 128 | Four-on-the-floor kick, acid bass, minimal lead, drops and risers |
| **dnb** | 174 | Breakbeats, heavy sub bass, reese, atmospheric pads, snare rolls |
| **lofi** | 85 | Jazzy vibraphone chords, brushy drums, vinyl crackle, Rhodey lead |
| **reggae** | 75 | One-drop to steppers, chord skank on 2 and 4, organ bubble, melodic bass with walk-ups |
| **dub** | 70 | Dark phrygian, sparse arrangement, every lead note thrown into delay |
| **goa** | 145 | Rolling acid bass, eastern modes, psychedelic FM lead, archive-sourced voice samples |
| **piano** | 60 | Neoclassical solo piano. Sparse rolled chords, modal cadences, cathedral reverb. Real Salamander samples when installed |
| **ambient** | 70 | No drums. Evolving drones, shimmering pads, slow arpeggios, pure texture |

## Works with any AI coding tool

Beatpilot doesn't care what writes the code — it just needs to know something is happening. There are three ways to connect it:

### Claude Code (plugin — built in)

The plugin runs inside Claude Code as a mod (needs a recent Claude Code with plugin function hooks). It hears every prompt, tool call, agent and turn in-process, owns the ChucK engine for the session (it stops when the session ends), and draws the player, status line and optional phrase meter.

It works in the terminal and in the Claude desktop app's Code tab (local sessions: the engine plays on the machine Claude Code runs on).

Settings live in `/config` under Beatpilot:

| Setting | Default | What it does |
|---|---|---|
| Genre | techno | Which engine plays (also switchable from the player or `/beatpilot <genre>`) |
| Now playing in the status line | on | Genre, key, energy and bar |
| Play bar above the prompt | on | The 16-bar phrase, a genre dropdown and a pause/play button: click it, or `ctrl+x tab` then `p` |
| New tune per prompt | on | Each prompt gets its own key and melody. Off: one tune per project |
| Play in headless sessions | off | Also play during `claude -p` / SDK runs that no app is attached to |

`./install.sh` is the older route: shell hooks in `~/.claude/settings.json`, for setups without the plugin. Use one or the other, not both.

### GitHub Copilot CLI (hooks)

Add to `~/.copilot/config.json`:

```json
{
  "hooks": {
    "userPromptSubmitted": [{ "type": "command", "bash": "/path/to/beatpilot/adapters/copilot-cli.sh" }],
    "preToolUse":          [{ "type": "command", "bash": "/path/to/beatpilot/adapters/copilot-cli.sh" }],
    "postToolUse":         [{ "type": "command", "bash": "/path/to/beatpilot/adapters/copilot-cli.sh" }],
    "errorOccurred":       [{ "type": "command", "bash": "/path/to/beatpilot/adapters/copilot-cli.sh" }]
  }
}
```

### Cursor, Codex, Aider, or anything else (file watcher)

```bash
# Start watching your project directory
./adapters/filewatcher.sh /path/to/your/project

# Stop watching
./adapters/filewatcher.sh --stop
```

The watcher monitors file changes and maps activity frequency to energy levels. Uses `fswatch` if available (event-driven), otherwise polls with `find`.

Add to your shell profile to auto-start:
```bash
# ~/.zshrc or ~/.bashrc
beatpilot-watch() { /path/to/beatpilot/adapters/filewatcher.sh "${1:-.}"; }
```

### Direct state control (for custom integrations)

```bash
# write-state.sh <energy 0-3> [content | - | --keep]
./adapters/write-state.sh 2 "add a login page"   # new task: new tune
./adapters/write-state.sh 3 --keep               # busier, same tune
echo "$PROMPT" | ./adapters/write-state.sh 2 -   # content on stdin
```

State lives in a private per-user directory (`$XDG_RUNTIME_DIR/beatpilot`, or `$TMPDIR/beatpilot-<uid>`); `lib/paths.sh --print` shows where.

## How it sounds

This isn't random notes over a drum loop. Every engine uses techniques from real composition:

- **Cell-based melodies** — a short 2-3 note figure gets repeated, transposed, inverted, and developed across a 4-bar phrase. Like a real composer working with a motif.
- **Bass derived from the lead** — both instruments share the same melodic DNA, so they sound like parts of the same piece.
- **Arrangement masks** — layers enter and exit across 16-bar phrases. Not everything plays all the time.
- **Chord progressions** — 4-chord sequences with occasional substitutions for harmonic surprise (jazz tritone subs in lofi, modal interchange in techno, etc.)
- **Motif variation** — the melody changes subtly each time it repeats: dropped notes, octave jumps, approach notes. Your ear never gets bored.
- **Drum micro-variation** — ghost notes shift bar to bar. No two bars are perfectly identical.
- **Velocity humanization** — every hit has ±5% jitter. Subtle, but the difference between "music" and "MIDI playback."
- **Occasional FX** — filter sweeps, reverb washes, delay swells. ~40% chance at phrase boundaries, like a DJ turning knobs.
- **Dramatic intros** — when music returns from silence, ~50% chance of a filtered buildup that sweeps open and drops into the full groove.
- **Swing** — every genre has genre-appropriate shuffle. Lofi is heavy, DnB is subtle, techno sits in between.

All of this is **seed-deterministic** — the same coding activity produces the same musical result every time.

## Energy system

Your activity controls an **energy** level (0–3) that determines how many layers play:

| Energy | What plays | Triggered by |
|--------|-----------|-------------|
| **0** | Silence (fadeout) | Inactivity |
| **1** | Kick + basic rhythm | End of a turn, decay from higher levels |
| **2** | + bass, pads/keys, full groove | Prompts, tool calls |
| **3** | + lead melody, full arrangement | A busy stretch (10+ tool calls in 30 s), agents running |

A failed tool call is a moment of **tension** (one level down), not a breakdown: agents fail commands all the time and the groove shouldn't collapse every time a grep finds nothing.

Energy decays naturally over time. If your AI tool goes idle, the music strips back layer by layer and eventually fades to silence. When activity resumes, it builds back up — sometimes with a dramatic filtered intro.

## Content hashing

Each prompt's text is hashed into musical parameters:

- **Key** (0–11) — root note
- **Scale** (index) — genre-specific (pentatonic, minor, jazzy 7ths, harmonic minor, etc.)
- **Seed** (0–255) — selects chord progression, motif shape, arrangement template

Same prompt = same musical fingerprint. Before the first prompt (and for the file watcher) the tune comes from the project's path, so your codebase has a soundtrack. Tool calls only move the energy; they never re-roll the tune, so a piece gets to develop while Claude works. A new tune always comes in **at the next 16-bar phrase boundary**, never mid-phrase (straight away if the music was silent).

## Controls

### In Claude Code

```
/beatpilot                    Open the player
/beatpilot off | on           Pause / resume
/beatpilot dnb                Switch genre
/beatpilot vol 50             Set volume (0-100)
/beatpilot new                New tune from the next phrase
/beatpilot:music              Toggle on/off
/beatpilot:vibe dnb           Switch genre
/beatpilot:volume 50          Set volume (0-100)
/beatpilot:install-samples    Download optional CC0 sample pack
```

### From the terminal

```bash
./toggle.sh          # Toggle on/off
./vibe.sh dnb        # Switch genre
./volume.sh 50       # Set volume
./start.sh           # Start engine
./stop.sh            # Stop engine
```

## Samples (optional)

By default, all sounds are synthesized in real-time. For richer, more genre-specific drum sounds, install the optional CC0 sample pack:

```bash
./install-samples.sh
```

This downloads samples from [Virtuosity Drums](https://github.com/sfzinstruments/virtuosity_drums) (CC0 Public Domain) and converts them to WAV. Each genre gets its own sample set:

| Genre | Mic position | Character |
|-------|-------------|-----------|
| **Lofi** | Lo-fi mic | Warm, dusty, filtered — like a tape machine |
| **Techno** | Mid mic | Punchy, present, tight — studio monitor feel |
| **DnB** | Snare mic | Cracking, aggressive, close — in your face |
| **Reggae** | Room mic | Deep, woody (the skank is synthesized; guitar skank samples are not in the pack yet) |
| **Dub** | Room mic | Deep, spacious, reverberant + cross-stick rimshots |
| **Goa** | Mid mic | Punchy 4/4 + optional voice samples (drop-in `samples/goa/voice/voice_N.wav`) |
| **Piano** | Salamander Grand Piano V3 (CC0) | Yamaha C5 grand, 11 keyzones every 6 semitones, real piano replaces FM synthesis |
| **Ambient** | Close percussion | Triangle, belltree, sizzle cymbal, shaker textures |

When samples are installed, drum-heavy engines blend them with synthesis (~70% sample, 30% synth for warmth); piano switches its FM voices for real Salamander samples; goa adds voice clips. Delete `samples/` to go back to pure synthesis.

Requires `ffmpeg` for FLAC→WAV conversion (`brew install ffmpeg`).

## File structure

```
beatpilot/
├── adapters/
│   ├── write-state.sh      # Core: hashes content → musical params → state file
│   ├── claude-code.sh      # Claude Code adapter (hook JSON on stdin)
│   ├── copilot-cli.sh      # GitHub Copilot CLI adapter
│   └── filewatcher.sh      # Universal adapter (watches filesystem)
├── genres/
│   ├── techno.ck            # 128 BPM — kicks, acid, drops
│   ├── dnb.ck               # 174 BPM — breakbeats, reese, atmosphere
│   ├── lofi.ck              # 85 BPM — jazz chords, vinyl, Rhodey
│   ├── reggae.ck            # 75 BPM — one-drop, skank, organ bubble, melodic bass
│   ├── dub.ck               # 70 BPM — dark phrygian, every note delayed
│   ├── goa.ck               # 145 BPM — acid bass, FM lead, voice samples
│   ├── piano.ck             # 60 BPM — neoclassical solo piano, Salamander samples
│   └── ambient.ck           # 70 BPM — drones, shimmer, no drums
├── skills/                  # Claude Code slash commands
├── hooks/                   # Claude Code mod: events, engine, player, status line
├── lib/paths.sh             # Per-user runtime directory shared by everything
├── hook.sh                  # Shell hook entry point (./install.sh route)
├── start.sh / stop.sh / toggle.sh / vibe.sh / volume.sh
└── install.sh / uninstall.sh
```

## Create your own genre

```bash
cp genres/techno.ck genres/house.ck
# Edit BPM, drum patterns, synth params, chord progressions...
./vibe.sh house
```

See `CLAUDE.md` for the full sound design guidelines — 22 principles covering everything from cell-based composition and voice-leading to reverb tuning and how to measure the result. It's a complete handbook for building a genre engine that sounds like music, not a tech demo.

## How the audio works

Every engine is built in [ChucK](https://chuck.cs.princeton.edu/) — synthesis-first, with optional CC0 sample blends layered on top when `./install-samples.sh` has been run. With no samples installed, every genre still works as pure synthesis.

- **Drums**: SinOsc pitch sweeps (kick), filtered noise with ADSR (hats/snare/clap), optionally blended ~70/30 with real drum samples from Virtuosity Drums
- **Bass**: SinOsc/TriOsc through resonant LPF with per-note filter envelopes
- **Lead**: FM synthesis (DnB, goa), Rhodey model (lofi), detuned oscillator pairs (techno/dub), real Salamander Grand Piano samples (piano genre)
- **Pads**: Detuned TriOsc pairs with slow filter LFO, breathing dynamics
- **Effects**: 4-tap cross-fed delay reverb, lead delay with feedback, master HPF for sweeps
- **Dub special**: Dedicated delay throw bus — select notes get "thrown" into a high-feedback delay
- **Goa special**: Spoken-word voice clips routed through the lead delay at phrase boundaries
- **Reggae special**: Chord skank on beats 2 and 4 with an organ bubble on the off-beats

## Prerequisites

- **[ChucK](https://chuck.cs.princeton.edu/release/)** — `brew install chuck` / `apt install chuck`
- **jq** — `brew install jq` / `apt install jq` (for the shell hooks: Copilot CLI and `./install.sh`)
- Developed against ChucK 1.5.2
- **md5sum** or **md5** (included on macOS/Linux)
- Optional: **fswatch** for efficient file watching (`brew install fswatch`)

## Uninstall

```bash
# Plugin
/plugin uninstall beatpilot@agjmills

# Manual
./uninstall.sh
```

## License

MIT
