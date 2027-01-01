// engine.ck - Beatpilot Goa Trance Engine
// Driving 4/4 kick, rolling acid bass, eastern modes (phrygian/hijaz/harmonic minor),
// psychedelic FM lead drenched in delay, off-beat open hats — classic goa.
// Reads state from <run dir>/state (see lib/paths.sh), written by the adapters or the mod.

// ---- Runtime paths: `chuck genre.ck:<run dir>`; legacy /tmp without one ----
string statePath; string volumePath; string nowPath;
if(me.args() > 0) {
    me.arg(0) + "/state" => statePath;
    me.arg(0) + "/volume" => volumePath;
    me.arg(0) + "/now" => nowPath;
} else {
    "/tmp/beatpilot-state" => statePath;
    "/tmp/beatpilot-volume" => volumePath;
    "" => nowPath;
}
-1 => int musicSig; // key/scale/seed currently applied (-1 = none yet)


// ============ SAMPLE DETECTION ============
me.dir() + "/../samples/goa/" => string smpDir;
0 => int useSamples;

// ============ CLOCK ============
145.0 => float BPM;
(60.0 / BPM / 4.0)::second => dur stepDur;
(stepDur / 1::ms) / 4.0 => float SUBMS; // ms per quarter step, the unit the control rates were tuned in
0.5 => float swingAmt; // goa is straight — driving, no shuffle

// ============ STATE ============
0 => int energy;
0 => int key;
0 => int scaleType;
0 => int seed;
0 => int lastEventTs;
0 => int stepCount;
0 => int barsSinceEvent;
0.0 => float masterGain;
0.0 => float masterTarget;
0.8 => float volume;
0 => int drumFill;
0 => int arrLevel;
0 => int keyOff;
0 => int keyEff;
-1 => int pendEnergy;
4 => int curDrum;
1 => int curBass;
-1 => int buildBar;
0.0 => float buildP;

// ============ FX STATE ============
0 => int fxType;
0 => int fxBar;
0 => int fxLen;

// ============ INTRO STATE ============
0 => int introActive;
0 => int introBar;
0 => int introLen;
20.0 => float hpfTarget;
20.0 => float hpfCur;

// ============ PHRASE / SONG STRUCTURE ============
// Goa progressions stay in dark/eastern territory. Degrees index the 7-note
// mode below, and each scale gets its own set so every chord is a real major
// or minor triad in that mode (no diminished/augmented accidents):
//   phrygian: i bII bIII iv bVI bvii   phrygian dominant: I bII iv bvii
//   harmonic minor: i iv V VI          aeolian: i bIII iv v bVI bVII
[[[0, 1, 6, 1], [0, 5, 6, 1], [0, 3, 5, 1], [0, 2, 3, 1]],
 [[0, 1, 0, 6], [0, 1, 6, 1], [0, 3, 6, 1], [0, 6, 3, 1]],
 [[0, 5, 3, 4], [0, 4, 5, 4], [0, 3, 0, 4], [0, 5, 0, 4]],
 [[0, 5, 6, 4], [0, 5, 2, 6], [0, 6, 5, 6], [0, 3, 5, 6]]] @=> int progsAll[][][];
// Consonant chord degrees per scale — chord substitutions pick from these
[[1, 2, 3, 5, 6], [1, 3, 6], [3, 4, 5], [2, 3, 4, 5, 6]] @=> int goodDeg[][];
progsAll[0] @=> int progs[][];
-99 => int REST; // rest marker in motif/bassLine (negative degrees are real notes)
0 => int progIdx;
0 => int chordIdx;
0 => int chordRoot;
0 => int phraseBar;
0 => int phraseRepeat;
int chordSub[4];

64 => int PHRASE_LEN;
int motif[64];
int bassLine[64];
0 => int motifGenerated;
0 => int phraseStep;
0 => int peakStep;

int arrangement[16];
int drumLv[16];   // 0 out, 1 tops, 2 kick + hats, 3 full, 4 build (no kick)
int bassGate[16];
int bassAcc[64];
int bassSld[64];

fun int floorDiv(int a, int b) {
    if(a >= 0) return a / b;
    return -((-a + b - 1) / b);
}

fun int iabs(int x) {
    if(x < 0) return -x;
    return x;
}

fun float jitter(int n) {
    (n * 1103515245 + 12345) & 0x7fffffff => int h;
    return ((h >> 8) % 1001 - 500) / 10000.0;
}

fun void setForm(int a[], int d[], int b[]) {
    for(0 => int i; i < 16; i++) { a[i] => arrangement[i]; d[i] => drumLv[i]; b[i] => bassGate[i]; }
}

// Five passes: statement, development, breakdown (build in its last 4 bars),
// drop in a new key, stripped version. The cell and scale never change.
fun void setArrangement() {
    phraseRepeat % 5 => int f;
    [1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1] @=> int on[];
    [3,3,3,3,3,3,3,3,3,3,3,3,3,3,3,3] @=> int full[];
    if(f == 0) {
        setForm([2,2,2,2, 3,3,3,3, 3,3,3,3, 2,2,2,2], [2,2,2,2, 3,3,3,3, 3,3,3,3, 3,3,3,3], on);
    } else if(f == 1) {
        if((seed + phraseRepeat / 5) % 2 == 0) setForm([3,3,3,3, 2,2,2,2, 3,3,3,3, 3,3,3,3], full, on);
        else setForm([1,1,1,1, 3,3,3,3, 2,2,2,2, 3,3,3,3], full, on);
    } else if(f == 2) {
        setForm([2,2,2,2, 3,3,3,3, 3,3,3,3, 2,2,2,2], [0,0,0,0, 1,1,1,1, 1,1,1,1, 4,4,4,4],
                [0,0,0,0, 0,0,0,0, 1,1,1,1, 1,1,1,1]);
    } else if(f == 3) {
        setForm([3,3,3,3, 3,3,3,3, 3,3,3,3, 2,2,2,2], full, on);
    } else {
        setForm([1,1,1,1, 2,2,2,2, 3,3,3,3, 1,1,1,1], [3,3,3,3, 3,3,3,3, 2,2,2,2, 3,3,3,3], on);
    }
    if(f == 3) 5 => keyOff; else 0 => keyOff;
    key + keyOff => keyEff;
}

fun void generateMotif() {
    seed => int s;
    for(0 => int i; i < PHRASE_LEN; i++) REST => motif[i];

    // Goa cell: tight intervals, often climbing — eastern feel
    int cellDeg[3];
    int cellPos[3];
    0 => cellDeg[0];
    [1, 2, 1, -1, 2, 3] @=> int leaps[];
    leaps[s % leaps.cap()] => int leap1;
    leap1 => cellDeg[1];
    [1, 2, -1, 1, 0] @=> int resolves[];
    // A cell that returns to its first note (0,1,0) is its own retrograde
    for(0 => int k; k < resolves.cap(); k++) {
        cellDeg[1] + resolves[((s / 7) + k) % resolves.cap()] => cellDeg[2];
        if(cellDeg[2] != cellDeg[0]) break;
    }

    // Goa rhythm: tight, driving — every other 16th
    [[0, 2, 4], [0, 2, 6], [2, 4, 6], [0, 4, 6], [0, 2, 8]] @=> int cellRhythms[][];
    cellRhythms[(s / 11) % cellRhythms.cap()] @=> int cR[];
    cR[0] => cellPos[0]; cR[1] => cellPos[1]; cR[2] => cellPos[2];

    (s / 13) % 3 => int varType;

    // Bar 1: cell
    for(0 => int i; i < 3; i++) cellDeg[i] => motif[cellPos[i]];

    // Bar 2: cell varied — up a third, retrograde or inverted
    if(varType == 0) {
        for(0 => int i; i < 3; i++) cellDeg[i] + 2 => motif[16 + cellPos[i]];
    } else if(varType == 1) {
        cellDeg[2] => motif[16 + cellPos[0]];
        cellDeg[1] => motif[16 + cellPos[1]];
        cellDeg[0] => motif[16 + cellPos[2]];
    } else {
        for(0 => int i; i < 3; i++) -cellDeg[i] => motif[16 + cellPos[i]];
    }

    // Bar 3: ascending climax — classic goa "up the scale" peak
    for(0 => int i; i < 3; i++) cellDeg[i] + 4 => motif[32 + cellPos[i]];
    cellDeg[1] + 4 => motif[32 + 8];
    cellDeg[2] + 4 => motif[32 + 10];
    cellDeg[1] + 5 => motif[32 + 12];
    cellDeg[2] + 5 => motif[32 + 14];
    32 => peakStep;
    for(32 => int i; i < 48; i++) {
        if(motif[i] != REST && (motif[peakStep] == REST || motif[i] > motif[peakStep])) i => peakStep;
    }

    // Bar 4: descend back to root
    cellDeg[2] => motif[48];
    cellDeg[1] => motif[52];
    cellDeg[0] => motif[56];
    0 => motif[60];

    // The goa/psy roll: K-b-b-b. The kick owns every beat, the bass fills the
    // three 16ths after it: mostly root, the cell's interval as the passing
    // tone on the last 16th of beats 2 and 4, octave lifts in the busy bar 3.
    for(0 => int i; i < PHRASE_LEN; i++) {
        if(i % 4 == 0) REST => bassLine[i];
        else if(i % 8 == 7) cellDeg[1] => bassLine[i];
        else 0 => bassLine[i];
    }
    for(16 => int i; i < 32; i++) {
        if(i % 8 == 7) {
            if(varType == 0) cellDeg[1] + 2 => bassLine[i];
            else if(varType == 1) cellDeg[2] => bassLine[i];
            else -cellDeg[1] => bassLine[i];
        }
    }
    for(32 => int i; i < 48; i++) {
        if(i % 4 == 3) cellDeg[((i - 32) / 4) % 3] => bassLine[i];
        else if(i % 8 == 2) 7 => bassLine[i];
    }
    for(48 => int i; i < 64; i++) if(i % 4 != 0) 0 => bassLine[i];
    // 303-style octave lifts on the 2nd 16th after the kick
    (s / 17) % 3 => int liftT;
    for(0 => int i; i < 48; i++) {
        if(i % 4 == 2 && bassLine[i] == 0) {
            if(liftT == 0 || (liftT == 1 && (i / 4) % 2 == 0) || (liftT == 2 && (i / 4) % 2 == 1)) 7 => bassLine[i];
        }
    }
    // Passing tones stay stepwise from the root or land on a chord tone
    for(0 => int i; i < PHRASE_LEN; i++) {
        if(bassLine[i] == REST) continue;
        bassLine[i] - floorDiv(bassLine[i], 7) * 7 => int rel;
        if(rel == 3) bassLine[i] + 1 => bassLine[i];
        else if(rel == 5) bassLine[i] - 1 => bassLine[i];
    }
    // Accents on lifted and passing notes; slides into any note that changes pitch
    for(0 => int i; i < PHRASE_LEN; i++) {
        0 => bassAcc[i]; 0 => bassSld[i];
        if(bassLine[i] == REST) continue;
        if(bassLine[i] != 0) 1 => bassAcc[i];
        bassLine[(i + 63) % 64] => int pv;
        if(pv != REST && pv != bassLine[i]) 1 => bassSld[i];
    }

    setArrangement();

    0 => phraseStep;
    1 => motifGenerated;
}

// ============ VOICE TRIGGER STATE ============
0 => int voiceCooldown;  // bars to wait before next voice trigger
0 => int voiceLastIdx;   // last sample index used (avoid repeats)

// ============ MASTER BUS ============
Gain masterL => HPF fxHPFL => Dyno limL => dac.left;
Gain masterR => HPF fxHPFR => Dyno limR => dac.right;
20.0 => fxHPFL.freq; 0.8 => fxHPFL.Q;
20.0 => fxHPFR.freq; 0.8 => fxHPFR.Q;
limL.limit(); 0.7 => limL.thresh; 5::ms => limL.attackTime; 100::ms => limL.releaseTime;
limR.limit(); 0.7 => limR.thresh; 5::ms => limR.attackTime; 100::ms => limR.releaseTime;
0.0 => masterL.gain; 0.0 => masterR.gain;
1.11 => float OUT_TRIM;

fun void setHPF(float f) {
    f => fxHPFL.freq;
    f => fxHPFR.freq;
}

// Held here: an unreferenced Pan2 is freed and silences its source
Pan2 @ pans[32];
0 => int panCount;

fun Pan2 route(UGen src, float pos) {
    Pan2 p;
    p @=> pans[panCount];
    panCount + 1 => panCount;
    pos => p.pan;
    src => p;
    p.left => masterL;
    p.right => masterR;
    return p;
}

// ============ SAMPLE BUFFERS ============
SndBuf smpKick => Gain smpKickG;
SndBuf smpHat => Gain smpHatG;
SndBuf smpHatOpen => Gain smpHatOpenG;
SndBuf smpClap => Gain smpClapG;
0.0 => smpKickG.gain; 0.0 => smpHatG.gain;
0.0 => smpHatOpenG.gain; 0.0 => smpClapG.gain;
route(smpKickG, 0.0); route(smpHatG, -0.25); route(smpHatOpenG, 0.3); route(smpClapG, 0.0);

FileIO smpTest;
if(smpTest.open(smpDir + "kick.wav", FileIO.READ)) {
    smpTest.close();
    smpKick.read(smpDir + "kick.wav");
    smpHat.read(smpDir + "hat_closed.wav");
    smpHatOpen.read(smpDir + "hat_open.wav");
    smpClap.read(smpDir + "clap.wav");
    smpKick.samples() => smpKick.pos;
    smpHat.samples() => smpHat.pos;
    smpHatOpen.samples() => smpHatOpen.pos;
    smpClap.samples() => smpClap.pos;
    1 => useSamples;
    <<< "Beatpilot [goa]: samples loaded" >>>;
} else {
    <<< "Beatpilot [goa]: no samples found, using synthesis" >>>;
}

// ============ VOICE SAMPLES (the goa staple) ============
// Up to 8 voice clips loaded from samples/goa/voice/voice_*.wav
// Played sparingly — at phrase boundaries, breakdowns, new phases.
// Routes through the lead delay for that classic goa cinematic-with-echo feel.
Gain voiceG;
SndBuf voice1 => voiceG;
SndBuf voice2 => voiceG;
SndBuf voice3 => voiceG;
SndBuf voice4 => voiceG;
SndBuf voice5 => voiceG;
SndBuf voice6 => voiceG;
SndBuf voice7 => voiceG;
SndBuf voice8 => voiceG;
0.45 => voiceG.gain; // sits under the mix; the delays carry the echo
route(voiceG, 0.0);
SndBuf @ voices[8];
voice1 @=> voices[0]; voice2 @=> voices[1]; voice3 @=> voices[2]; voice4 @=> voices[3];
voice5 @=> voices[4]; voice6 @=> voices[5]; voice7 @=> voices[6]; voice8 @=> voices[7];
0 => int voiceCount;
me.dir() + "/../samples/goa/voice/" => string voiceDir;
for(0 => int vi; vi < 8; vi++) {
    voiceDir + "voice_" + (vi + 1) + ".wav" => string vpath;
    FileIO vTest;
    if(vTest.open(vpath, FileIO.READ)) {
        vTest.close();
        voices[vi].read(vpath);
        voices[vi].samples() => voices[vi].pos; // start silent
        vi + 1 => voiceCount;
    }
}
if(voiceCount > 0) <<< "Beatpilot [goa]: ", voiceCount, " voice samples loaded" >>>;

// ============ SCALES (full 7-note eastern/dark modes) ============
// 0: phrygian — dark eastern       1: phrygian dominant (hijaz) — goa staple
// 2: harmonic minor — cinematic    3: aeolian — darker, open
[[0,1,3,5,7,8,10], [0,1,4,5,7,8,10], [0,2,3,5,7,8,11], [0,2,3,5,7,8,10]] @=> int scales[][];

fun int note(int degree, int octave) {
    scales[scaleType] @=> int scl[];
    scl.cap() => int n;
    floorDiv(degree, n) => int oct;
    return keyEff + (octave + oct) * 12 + scl[degree - oct * n];
}

// Transpose by chord root toward the nearest direction (voice-leading):
// degrees 4-6 go down instead of up, keeping lead and bass in one register.
fun int chordOffset() {
    if(chordRoot >= 4) return chordRoot - 7;
    return chordRoot;
}

// ============ KICK (deep, punchy 4/4) ============
SinOsc kickOsc => Gain kickG;
0.0 => kickOsc.gain;
0.4 => kickG.gain;
Noise kickClick => BPF kickClickBP => ADSR kickClickEnv => kickG;
3500.0 => kickClickBP.freq; 1.5 => kickClickBP.Q;
kickClickEnv.set(0.2::ms, 8::ms, 0.0, 3::ms);
0.3 => kickClick.gain;
route(kickG, 0.0);

// Goa: pure 4-on-floor at all energies above 0
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0],
 [1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0],
 [1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0]] @=> int kPat[][];

[1.0, 0.3, 0.9, 0.35, 0.95, 0.3, 0.85, 0.4, 0.95, 0.3, 0.9, 0.35, 0.9, 0.35, 0.85, 0.5] @=> float hatVel[];
[1.0, 0.0, 0.0, 0.0, 0.95, 0.0, 0.0, 0.0, 0.95, 0.0, 0.0, 0.0, 0.9, 0.0, 0.0, 0.0] @=> float kickVel[];

// ============ CLOSED HAT ============
Noise chN => HPF chHP => ADSR chEnv => Gain chG;
9000.0 => chHP.freq;
chEnv.set(0.3::ms, 18::ms, 0.0, 5::ms);
0.06 => chG.gain;
route(chG, -0.25);

// Closed hats: off-beat at energy 1, 16th ghosts around the open hat above
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0],
 [0,1,0,1,0,1,0,1,0,1,0,1,0,1,0,1],
 [1,1,0,1,1,1,0,1,1,1,0,1,1,1,0,1]] @=> int chPat[][];

// ============ OPEN HAT (classic trance off-beats) ============
Noise ohN => BPF ohBP => ADSR ohEnv => Gain ohG;
9500.0 => ohBP.freq; 1.8 => ohBP.Q;
ohEnv.set(1::ms, 180::ms, 0.04, 120::ms);
0.06 => ohG.gain;
route(ohG, 0.3);

// Open hat on every off-beat (the "and": steps 2, 6, 10, 14) at energy 2+ — the trance pulse
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0],
 [0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0]] @=> int ohPat[][];

// ============ ACID BASS (the goa squelch) ============
// Saw + sub-sine through resonant LPF with per-note envelope
SawOsc bassOsc1 => LPF bassF => Gain bassG;
SawOsc bassOsc2 => bassF;  // detuned partner
SinOsc bassSub => Gain bassSubG;  // sub layer
0.5 => bassOsc1.gain; 0.4 => bassOsc2.gain;
0.0 => bassSub.gain; 0.5 => bassSubG.gain;
600.0 => bassF.freq; 6.0 => bassF.Q;  // high resonance = squelch
0.13 => bassG.gain;
route(bassG, 0.0); route(bassSubG, 0.0);
0.0 => float bassEnv;        // per-note amplitude env
0.0 => float bassFreqC; 0.0 => float bassFreqT; 0.0 => float bassSubC; 0.0 => float bassSubT;
0 => int bassSlide;
1.0 => float bassPeak;
0 => int bassAtk;
0.0 => float bassFiltEnv;    // per-note filter env
600.0 => float bassRest;
0.0 => float bassDriftPhase;

// ============ LEAD (psychedelic FM) ============
// Detuned saw pair plus an FM pair (index ~2.5, falling with the note) through a
// resonant LPF whose cutoff is swept by a per-note envelope.
SawOsc ldSaw1 => LPF ldF => ADSR ldEnv => Gain ldDry;
SawOsc ldSaw2 => ldF;
SinOsc ldMod => SinOsc ldOsc => ldF;
ldMod => SinOsc ldOsc2 => ldF;
2 => ldOsc.sync; 2 => ldOsc2.sync;   // FM mode (2 = FM; 3 is not a valid mode)
0.30 => ldSaw1.gain; 0.30 => ldSaw2.gain; 0.25 => ldOsc.gain; 0.20 => ldOsc2.gain;
ldEnv.set(3::ms, 140::ms, 0.55, 90::ms);
1500.0 => ldF.freq; 4.0 => ldF.Q;
0.0 => ldDry.gain;
route(ldDry, 0.0);
440.0 => float ldFreq;
900.0 => float ldFiltBase;
0.0 => float ldFiltEnvV;
1000.0 => float ldFiltPeakV;
0.0 => float ldModHz;
0.0 => float ldDriftPhase;
0 => int ldGate;
0 => int lastLdMidi;

// Goa lead delays: 3/16 (dotted-eighth) left and a quarter right. Wet is tapped
// outside the feedback loop so it sets the echo level independently of the tail.
0.50 => float dFb1Base; 0.36 => float dWet1Base;
0.40 => float dFb2Base; 0.28 => float dWet2Base;
ldDry => Delay ldDly1 => LPF ldDlyF1 => Gain ldDlyFb1 => ldDly1;
(stepDur * 3) => ldDly1.max => ldDly1.delay;
ldDlyF1 => Gain ldWet1;
2200.0 => ldDlyF1.freq;
dFb1Base => ldDlyFb1.gain; dWet1Base => ldWet1.gain;
route(ldWet1, -0.6);

ldDry => Delay ldDly2 => LPF ldDlyF2 => Gain ldDlyFb2 => ldDly2;
(stepDur * 4) => ldDly2.max => ldDly2.delay;
ldDlyF2 => Gain ldWet2;
1800.0 => ldDlyF2.freq;
dFb2Base => ldDlyFb2.gain; dWet2Base => ldWet2.gain;
route(ldWet2, 0.6);

voiceG => ldDly1;
voiceG => ldDly2;

// ============ PAD (atmospheric, slow) ============
// Left: root + third; right: drifting root partner + fifth.
TriOsc padOsc1 => LPF padFL => Gain padGL;
SinOsc padOsc2 => padFL;
TriOsc padOsc3 => LPF padFR => Gain padGR;
TriOsc padOsc4 => padFR;
0.22 => padOsc1.gain; 0.20 => padOsc2.gain; 0.20 => padOsc3.gain; 0.22 => padOsc4.gain;
route(padGL, -0.4); route(padGR, 0.4);
0.0 => float padRootFreq;
0.0 => float padDriftPhase;
500.0 => padFL.freq; 1.6 => padFL.Q;
500.0 => padFR.freq; 1.6 => padFR.Q;
0.0 => padGL.gain; 0.0 => padGR.gain;
500.0 => float padFreqCur;
0.0 => float padGainCur;
0.0 => float padGainTarget;
500.0 => float padFiltTarget;
0.0 => float padLfoPhase;
[52, 56, 59] @=> int padVox[];

fun void setPadQ(float q) {
    q => padFL.Q;
    q => padFR.Q;
}

// ============ CLAP (on 2 and 4) ============
Noise clpN => BPF clpBP => ADSR clpEnv => Gain clpG;
1300.0 => clpBP.freq; 2.2 => clpBP.Q;
clpEnv.set(0.5::ms, 70::ms, 0.0, 25::ms);
0.0 => clpG.gain;
route(clpG, 0.0);

[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0]] @=> int clpPat[][];

// ============ SHAKER (16ths, accents on the off-16ths) AND SNARE ============
Noise shN => HPF shHP => ADSR shEnv => Gain shG;
7000.0 => shHP.freq;
shEnv.set(0.5::ms, 22::ms, 0.0, 8::ms);
0.0 => shG.gain;
route(shG, 0.2);

Noise snN => BPF snBP => ADSR snEnv => Gain snG;
SinOsc snTone => snEnv;
2200.0 => snBP.freq; 0.9 => snBP.Q;
190.0 => snTone.freq; 0.35 => snTone.gain;
snEnv.set(0.5::ms, 85::ms, 0.0, 35::ms);
0.0 => snG.gain;
route(snG, 0.0);

// ============ RISER ============
Noise riserN => BPF riserBP => Gain riserG;
500.0 => riserBP.freq; 4.0 => riserBP.Q;
0.0 => riserG.gain;
500.0 => float riserFreqTarget;
route(riserG, 0.0);

SinOsc impactOsc => Gain impactG;
0.0 => impactOsc.gain;
0.0 => impactG.gain;
route(impactG, 0.0);

// ============ REVERB (4-tap, prime-ratio, cross-fed, LP darkened) ============
// Space for pad, lead, clap, open hat and voice. Kick and bass stay dry and tight.
Gain revSend => HPF revHP => Gain revIn;
220.0 => revHP.freq;
0.25 => revSend.gain;
Gain revFb;
Gain revOutL => masterL;
Gain revOutR => masterR;
0.42 => float revFbBase; 0.7 => float revOutBase;
revFbBase / 2.5 => revFb.gain; // 4 taps summed: DC loop gain 4*0.17 = 0.67 (<1, stable)
revOutBase => revOutL.gain; revOutBase => revOutR.gain;
Delay rvTap[4];
LPF rvLP[4];
[61.0, 89.0, 127.0, 173.0] @=> float rvMs[];
for(0 => int i; i < 4; i++) {
    revIn => rvTap[i] => rvLP[i];
    rvLP[i] => revFb;
    if(i % 2 == 0) rvLP[i] => revOutL; else rvLP[i] => revOutR;
    2600.0 => rvLP[i].freq;
    250::ms => rvTap[i].max;
    rvMs[i]::ms => rvTap[i].delay;
}
revFb => revIn;
padGL => revSend; padGR => revSend; ldDry => revSend; ldWet1 => revSend; ldWet2 => revSend;
clpG => revSend; ohG => revSend; voiceG => revSend; snG => revSend;

// ============ DRUM HITS (synth, or samples layered under a quieter synth) ============
fun void kickShred(float vel) {
    0.0 => kickOsc.phase;
    for(0 => int k; k < 240; k++) {
        k / 1000.0 => float t;
        48.0 + 150.0 * Math.exp(-t / 0.012) => kickOsc.freq;
        vel * Math.exp(-t / 0.055) * Math.min(1.0, (k + 1) / 2.0) => kickOsc.gain;
        1::ms => now;
    }
    0.0 => kickOsc.gain;
}

fun void hitKick(float v) {
    if(useSamples) { 0 => smpKick.pos; v * 0.12 => smpKickG.gain; }
    v * 0.85 => float a;
    v * 0.3 => kickClick.gain;
    if(useSamples) { a * 0.3 => a; kickClick.gain() * 0.3 => kickClick.gain; }
    kickClickEnv.keyOn();
    spork ~ kickShred(a);
}

fun void hitCh(float v) {
    if(useSamples) { 0 => smpHat.pos; 0.07 + 0.09 * v => smpHatG.gain; }
    0.035 + 0.07 * v => chG.gain;
    if(useSamples) chG.gain() * 0.3 => chG.gain;
    chEnv.keyOn();
}

fun void hitOh(float v) {
    if(useSamples) { 0 => smpHatOpen.pos; 0.07 + 0.09 * v => smpHatOpenG.gain; }
    0.055 + 0.07 * v => ohG.gain;
    if(useSamples) ohG.gain() * 0.3 => ohG.gain;
    ohEnv.keyOn();
}

fun void hitClap(float v) {
    if(useSamples) { 0 => smpClap.pos; 0.18 * v => smpClapG.gain; }
    0.28 * v => clpG.gain;
    if(useSamples) clpG.gain() * 0.3 => clpG.gain;
    clpEnv.keyOn();
}

fun void hitShaker(float v) {
    0.09 * v => shG.gain;
    shEnv.keyOn();
}

fun void hitSnare(float v) {
    0.22 * v => snG.gain;
    snEnv.keyOn();
}

fun void snareLater(float v) {
    (stepDur / 2) => now;
    hitSnare(v);
}

// ============ PAD VOICING ============
// Closest triad voicing (one note per chord tone, closed position) to the last one
fun void voicePad() {
    int pc[3];
    for(0 => int i; i < 3; i++) note(chordRoot + 2 * i, 4) % 12 => pc[i];
    1000 => int best;
    int pick[3];
    for(52 => int a; a <= 71; a++) {
        if(a % 12 != pc[0]) continue;
        for(52 => int b; b <= 71; b++) {
            if(b % 12 != pc[1]) continue;
            for(52 => int c; c <= 71; c++) {
                if(c % 12 != pc[2]) continue;
                a => int hi; a => int lo;
                if(b > hi) b => hi; if(b < lo) b => lo;
                if(c > hi) c => hi; if(c < lo) c => lo;
                if(hi - lo > 9) continue;
                a + b + c - hi - lo => int mid;
                iabs(lo - padVox[0]) + iabs(mid - padVox[1]) + iabs(hi - padVox[2]) => int cost;
                if(cost < best) {
                    cost => best;
                    lo => pick[0]; mid => pick[1]; hi => pick[2];
                }
            }
        }
    }
    if(best < 1000) for(0 => int i; i < 3; i++) pick[i] => padVox[i];
}

fun int chordTone(int m) {
    for(0 => int i; i < 3; i++) if(note(chordRoot + 2 * i, 0) % 12 == m % 12) return 1;
    return 0;
}

// ============ LEAD DEGREE (variation applied on read) ============
fun int leadDeg(int ps, int rep) {
    motif[ps] => int deg;
    if(deg == REST) return REST;
    // Rep 1 drops a note, never the resolution
    if(rep == 1 && ps < 56 && (seed + ps + phraseRepeat * 3) % 5 == 0) return REST;
    // On the beat, land on a chord tone (root/3rd/5th of the current chord)
    if(ps % 4 == 0) {
        scales[scaleType].cap() => int n;
        deg - floorDiv(deg, n) * n => int rel;
        if(rel == 1 || rel == 3 || rel == 5) deg - 1 => deg;
        else if(rel == 6) deg + 1 => deg;
    }
    return deg;
}

fun void boom() {
    0.5 => impactG.gain;
    45.0 => impactOsc.freq;
    0.9 => impactOsc.gain;
}

// ============ FX / INTRO PER-STEP ============
fun void applyFx(int s) {
    20.0 => float hp;
    if(introActive) {
        Math.min(1.0, (introBar * 16 + s) / (introLen * 16.0)) => float q;
        3500.0 * (1.0 - q) * (1.0 - q) + 20.0 => hp;
        if(introBar < introLen) {
            0.70 => ldDlyFb1.gain;
            dWet1Base * 1.3 => ldWet1.gain;
            revOutBase * 1.6 => revOutL.gain;
            revOutBase * 1.6 => revOutR.gain;
        } else {
            dFb1Base => ldDlyFb1.gain;
            dWet1Base => ldWet1.gain;
            revFbBase / 2.5 => revFb.gain;
            revOutBase => revOutL.gain;
            revOutBase => revOutR.gain;
        }
    } else if(buildBar >= 0) {
        20.0 + buildP * buildP * 1800.0 => hp;
    } else if(fxType > 0) {
        ((fxBar - 1) * 16 + s + 1) / (fxLen * 16.0) => float p;
        if(fxType == 1) {
            20.0 + p * p * 2500.0 => hp;
        } else if(fxType == 2) {
            (revFbBase + p * 0.15) / 2.5 => revFb.gain; // peak DC loop gain 0.91
            revOutBase + p * 0.6 => float ro;
            ro => revOutL.gain; ro => revOutR.gain;
            1.6 + p * 3.0 => float pq;
            setPadQ(pq);
        } else {
            dFb1Base + p * 0.35 => ldDlyFb1.gain;
            dWet1Base + p * 0.15 => ldWet1.gain;
        }
    } else {
        0.9968 => float k;
        revFb.gain() * k + (revFbBase / 2.5) * (1.0 - k) => revFb.gain;
        revOutL.gain() * k + revOutBase * (1.0 - k) => float ro;
        ro => revOutL.gain; ro => revOutR.gain;
        padFL.Q() * k + 1.6 * (1.0 - k) => float pq;
        setPadQ(pq);
        ldDlyFb1.gain() * k + dFb1Base * (1.0 - k) => ldDlyFb1.gain;
        ldWet1.gain() * k + dWet1Base * (1.0 - k) => ldWet1.gain;
    }
    hp => hpfTarget;
}

// ============ CONTROL RATE (1 ms) ============
fun float decayPerMs(float f) { return Math.pow(f, 1.0 / SUBMS); }
fun float followPerMs(float k) { return 1.0 - Math.pow(1.0 - k, 1.0 / SUBMS); }

fun void control() {
    Math.exp(-1.0 / 180.0) => float ldEnvDecay;
    decayPerMs(0.86) => float bassDecay;
    decayPerMs(0.93) => float bassFiltDecay;
    followPerMs(0.20) => float bassFiltFollow;
    0.0001 / SUBMS => float driftRate;
    decayPerMs(0.97) => float impactGainDecay;
    decayPerMs(0.998) => float impactFreqDecay;
    followPerMs(0.05) => float riserFollow;
    followPerMs(0.015) => float padFiltFollow;
    decayPerMs(0.9997) => float padFiltDecay;
    followPerMs(0.01) => float padGainFollow;
    followPerMs(0.02) => float masterFollow;
    1.0 - Math.exp(-1.0 / 40.0) => float hpfFollow;

    while(true) {
        // Bass: 3 ms attack, then pluck decay; filter env falls to a low resting value
        if(bassAtk) {
            bassEnv + (bassPeak - bassEnv) * 0.4 => bassEnv;
            if(bassEnv > bassPeak * 0.97) 0 => bassAtk;
        } else {
            bassEnv * bassDecay => bassEnv;
        }
        bassEnv * 0.13 => bassG.gain;
        bassEnv * 0.16 => bassSub.gain;
        bassFiltEnv * bassFiltDecay + bassRest * (1.0 - bassFiltDecay) => bassFiltEnv;
        bassF.freq() + (bassFiltEnv - bassF.freq()) * bassFiltFollow => bassF.freq;
        bassDriftPhase + driftRate => bassDriftPhase;
        1.0 => float k;
        if(bassSlide) 0.15 => k;
        bassFreqC + (bassFreqT - bassFreqC) * k => bassFreqC;
        bassSubC + (bassSubT - bassSubC) * k => bassSubC;
        bassFreqC => bassOsc1.freq;
        bassFreqC * (1.003 + Math.sin(bassDriftPhase) * 0.001) => bassOsc2.freq;
        bassSubC => bassSub.freq;

        if(impactG.gain() > 0.01) {
            impactG.gain() * impactGainDecay => impactG.gain;
            impactOsc.freq() * impactFreqDecay => impactOsc.freq;
        } else {
            0.0 => impactG.gain;
            0.0 => impactOsc.gain;
        }

        riserBP.freq() + (riserFreqTarget - riserBP.freq()) * riserFollow => riserBP.freq;

        ldFiltEnvV * ldEnvDecay => ldFiltEnvV;
        ldFiltBase + ldFiltEnvV => ldF.freq;
        ldModHz * (0.3 + 0.7 * ldFiltEnvV / ldFiltPeakV) => ldMod.gain;
        ldDriftPhase + driftRate => ldDriftPhase;
        ldFreq * (1.003 + Math.sin(ldDriftPhase) * 0.001) => ldSaw2.freq;

        // Pad filter LFO rate follows the arrangement and the phrase position
        0.003 / SUBMS => float padLfoRate;
        if(arrLevel >= 3) padLfoRate * 1.5 => padLfoRate;
        if(phraseBar % 4 == 2) padLfoRate * 1.3 => padLfoRate;
        if(phraseBar >= 12) padLfoRate * 0.7 => padLfoRate;
        padLfoPhase + padLfoRate => padLfoPhase;
        Math.sin(padLfoPhase) * 250.0 => float padLfoMod;
        padFreqCur + ((padFiltTarget + padLfoMod) - padFreqCur) * padFiltFollow => padFreqCur;
        padFreqCur => padFL.freq;
        padFreqCur => padFR.freq;
        if(padFiltTarget > 400.0) padFiltTarget * padFiltDecay => padFiltTarget;
        padGainCur + (padGainTarget - padGainCur) * padGainFollow => padGainCur;
        padGainCur => padGL.gain;
        padGainCur => padGR.gain;
        padDriftPhase + driftRate => padDriftPhase;
        padRootFreq * (1.0 + Math.sin(padDriftPhase) * 0.002) => padOsc4.freq;

        hpfCur + (hpfTarget - hpfCur) * hpfFollow => hpfCur;
        setHPF(hpfCur);

        masterGain + (masterTarget - masterGain) * masterFollow => masterGain;
        masterGain * volume * OUT_TRIM => float mg;
        mg => masterL.gain;
        mg => masterR.gain;

        1::ms => now;
    }
}
spork ~ control();

// ============ STATE FILE READER ============
fun void readState() {
    FileIO f;
    if(f.open(statePath, FileIO.READ)) {
        Std.atoi(f.readLine()) => int newEnergy;
        Std.atoi(f.readLine()) => int newKey;
        Std.atoi(f.readLine()) => int newScale;
        Std.atoi(f.readLine()) => int newSeed;
        Std.atoi(f.readLine()) => int newTs;
        f.close();

        // A new tune waits for the phrase boundary (bar 15 -> 0) so phrases
        // finish; from silence, or the first time, it applies at once.
        newKey * 1000000 + newScale * 1000 + (newSeed % 1000) => int newSig;
        if(newTs > 0 && newSig != musicSig &&
           (musicSig < 0 || phraseBar == 15 || masterTarget < 0.01)) {
            newSig => musicSig;
            Math.srandom(newSeed * 7919 + newKey * 31 + newScale + 1);
            newKey % 12 => key;
            newScale % 4 => scaleType;
            progsAll[scaleType] @=> progs;
            newSeed % 256 => seed;
            seed % progs.cap() => progIdx;
            -1 => phraseBar; // the advance below lands it on bar 0
            0 => chordIdx;
            0 => phraseRepeat;
            for(0 => int ci; ci < 4; ci++) -1 => chordSub[ci];
            progs[progIdx][0] => chordRoot;
            generateMotif();
        }

        if(newTs != lastEventTs && newTs > 0) {
            newTs => lastEventTs;

            if(newEnergy > 3) 3 => newEnergy;
            if(newEnergy < 0) 0 => newEnergy;
            0 => barsSinceEvent;

            // Goa intro: HPF starts very high, long sweep down (about half of the returns)
            if(masterTarget < 0.01 && newEnergy >= 2) {
                if(newTs % 2 == 0) {
                    1 => introActive;
                    0 => introBar;
                    if((newTs / 2) % 2 == 0) 4 => introLen;
                    else 8 => introLen;
                    3500.0 => hpfTarget;
                    3500.0 => hpfCur;
                }
            }

            // A running tune changes energy on the next 4-bar boundary; from silence at once
            if(masterTarget < 0.01 || energy == 0) { newEnergy => energy; -1 => pendEnergy; }
            else newEnergy => pendEnergy;
            1.0 => masterTarget;
        }
    }
}

// ============ NOW PLAYING (read by the Claude Code mod) ============
fun void writeNow() {
    if(nowPath == "") return;
    FileIO nf;
    if(!nf.open(nowPath, FileIO.WRITE)) return;
    "" => string sc;
    for(0 => int i; i < scales[scaleType].cap(); i++) {
        if(i > 0) "," +=> sc;
        scales[scaleType][i] + "" +=> sc;
    }
    "" => string pr;
    for(0 => int i; i < progs[progIdx].cap(); i++) {
        if(i > 0) "," +=> pr;
        progs[progIdx][i] + "" +=> pr;
    }
    0 => int lvl;
    if(phraseBar >= 0 && phraseBar < 16) arrangement[phraseBar] => lvl;
    0 => int on;
    if(masterTarget > 0.01) 1 => on;
    "" => string ar;
    for(0 => int i; i < 16; i++) {
        if(i > 0) "," +=> ar;
        arrangement[i] + "" +=> ar;
    }
    nf.write("genre goa\n");
    nf.write("bpm " + (BPM $ int) + "\n");
    nf.write("tick " + stepCount + "\n");
    nf.write("energy " + energy + "\n");
    nf.write("key " + (keyEff % 12) + "\n");
    nf.write("seed " + seed + "\n");
    nf.write("scale " + sc + "\n");
    nf.write("prog " + pr + "\n");
    nf.write("chord " + chordIdx + "\n");
    nf.write("bar " + phraseBar + "\n");
    nf.write("level " + lvl + "\n");
    nf.write("arr " + ar + "\n");
    nf.write("playing " + on + "\n");
    nf.write("volume " + ((volume * 100.0) $ int) + "\n");
    nf.write("end\n");
    nf.close();
}

// ============ MAIN SEQUENCER ============
while(true) {
    stepCount % 16 => int s;
    if(s == 1) writeNow(); // after the bar boundary settled

    if(s == 0) {
        readState();
        FileIO vf;
        if(vf.open(volumePath, FileIO.READ)) {
            Std.atoi(vf.readLine()) => int vol;
            vf.close();
            if(vol >= 0 && vol <= 100) vol / 100.0 => volume;
        }
        barsSinceEvent + 1 => barsSinceEvent;

        phraseBar + 1 => phraseBar;
        if(phraseBar >= 16) {
            0 => phraseBar;
            phraseRepeat + 1 => phraseRepeat;
            for(0 => int ci; ci < 4; ci++) -1 => chordSub[ci];
            setArrangement();
            // Goa chord sub: swap one non-tonic chord for another real triad of the
            // mode (e.g. bII -> bvii in phrygian) — a surprise that stays in key
            if(phraseRepeat % 3 == 2 && energy >= 2) {
                1 + (seed * 13 + phraseRepeat) % 3 => int subIdx;
                goodDeg[scaleType] @=> int gd[];
                gd[(seed + phraseRepeat) % gd.cap()] => int sd;
                if(sd == progs[progIdx][subIdx]) gd[(seed + phraseRepeat + 1) % gd.cap()] => sd;
                sd => chordSub[subIdx];
            }
        }
        phraseBar / 4 => chordIdx;
        if(chordIdx >= progs[progIdx].cap()) 0 => chordIdx;
        progs[progIdx][chordIdx] => chordRoot;
        if(chordSub[chordIdx] >= 0) chordSub[chordIdx] => chordRoot;

        if(pendEnergy >= 0 && phraseBar % 4 == 0) {
            if(pendEnergy > energy && pendEnergy >= 3) boom();
            pendEnergy => energy;
            -1 => pendEnergy;
        }
        if(barsSinceEvent > 6 && energy > 0 && phraseBar % 4 == 0) {
            energy - 1 => energy;
            0 => barsSinceEvent;
        }

        if(barsSinceEvent > 10 && energy == 0) {
            0.0 => masterTarget;
        }

        if(energy < 2 || !motifGenerated) { 3 => curDrum; 1 => curBass; }
        else { drumLv[phraseBar] => curDrum; bassGate[phraseBar] => curBass; }

        0 => drumFill;
        if(energy >= 1 && motifGenerated && (curDrum == 2 || curDrum == 3)) {
            if(phraseBar == 15) 2 => drumFill;
            else if(phraseBar % 4 == 3) 1 => drumFill;
        }

        // The drop: bar 0 of the pass after the breakdown
        if(phraseBar == 0 && phraseRepeat % 5 == 3 && energy >= 2) boom();

        // Voice cooldown decay
        if(voiceCooldown > 0) voiceCooldown - 1 => voiceCooldown;

        if(voiceCount > 0 && voiceCooldown == 0 && energy >= 2 && phraseBar == 0 && phraseRepeat % 5 == 2) {
            (seed + phraseRepeat) % voiceCount => int vIdx;
            if(vIdx == voiceLastIdx && voiceCount > 1) (vIdx + 1) % voiceCount => vIdx;
            vIdx => voiceLastIdx;
            0 => voices[vIdx].pos;
            32 => voiceCooldown;
        }

        // Voice trigger at breakdown bar (bar 12) — ~40% chance when energy >= 2
        if(voiceCount > 0 && voiceCooldown == 0 && energy >= 2 && phraseBar == 12 && curDrum != 4) {
            (seed * 11 + phraseRepeat * 3 + stepCount / 256) % 5 => int vRoll;
            if(vRoll < 2) {
                (seed * 7 + phraseRepeat + stepCount / 512) % voiceCount => int vIdx;
                if(vIdx == voiceLastIdx && voiceCount > 1) (vIdx + 1) % voiceCount => vIdx;
                vIdx => voiceLastIdx;
                0 => voices[vIdx].pos;
                40 => voiceCooldown; // a vocal every few minutes, not every phrase
            }
        }

        if(introActive) {
            introBar + 1 => introBar;
            if(introBar > introLen) 0 => introActive;
        }

        // FX moments
        if(fxType == 0 && energy >= 2 && motifGenerated && phraseBar == 12 && curDrum != 4 && !introActive) {
            (seed * 7 + stepCount / 320) % 5 => int fxRoll;
            if(fxRoll < 2) {
                1 + (seed / 3 + phraseRepeat) % 3 => fxType;
                0 => fxBar;
                4 => fxLen;
            }
        }
        if(fxType > 0) {
            fxBar + 1 => fxBar;
            if(fxBar > fxLen) {
                0 => fxType; 0 => fxBar;
            }
        }
    }

    -1 => buildBar;
    0.0 => buildP;
    if(energy >= 2 && motifGenerated && curDrum == 4) {
        phraseBar - 12 => buildBar;
        (buildBar * 16 + s) / 64.0 => buildP;
    }
    applyFx(s);

    // ---- BUILD: kick out, hat and clap roll, riser ----
    if(buildBar >= 0) {
        0.04 + 0.09 * buildP => riserG.gain;
        500.0 + buildP * 9500.0 => riserFreqTarget;
        0.25 + 0.6 * buildP => float bv;
        if((buildBar == 0 && s % 4 == 2) || (buildBar == 1 && s % 2 == 0) || buildBar >= 2) hitCh(bv + jitter(seed * 7919 + stepCount * 31 + 2));
        if(buildBar == 2 && s % 4 == 0) hitClap(0.15 + 0.5 * buildP);
        if(buildBar == 3) {
            0.25 + 0.7 * ((s + 1) / 16.0) => float sv;
            if(s < 8) hitSnare(sv);
            else { hitSnare(sv); spork ~ snareLater(sv * 0.9); }
        }
    } else {
        0.0 => riserG.gain;
    }
    600.0 + (buildBar >= 0) * buildP * 2400.0 => bassRest;

    (seed + phraseBar * 7) % 8 => int drumVar;
    if(energy < 2 || curDrum < 1 || curDrum > 3) -1 => drumVar;
    (drumVar >= 0 && drumVar < 3 && s == 13) => int hatHole;

    // ---- KICK ----
    if((curDrum == 2 || curDrum == 3) && kPat[energy][s]) {
        0.5 + 0.5 * (kickVel[s] + jitter(seed * 7919 + stepCount * 31 + 1)) => float kVel;
        hitKick(kVel);
        0 => bassAtk;
        bassEnv * 0.15 => bassEnv; // sidechain: the kick owns the low end
    }

    // ---- HATS ----
    if(curDrum >= 1 && curDrum <= 3) {
        if(chPat[energy][s] && !hatHole) hitCh(hatVel[s] + jitter(seed * 7919 + stepCount * 31 + 2));
        if(ohPat[energy][s]) hitOh(hatVel[s] + jitter(seed * 7919 + stepCount * 31 + 3));
    }

    // ---- SHAKER ----
    if(energy >= 2 && curDrum >= 1 && curDrum <= 3) {
        if(s % 2 == 1) hitShaker(0.8 + jitter(seed * 7919 + stepCount * 31 + 5));
        else hitShaker(0.35 + jitter(seed * 7919 + stepCount * 31 + 6));
    }

    // ---- CLAP, with a snare under it at energy 3 ----
    if(curDrum == 3 && clpPat[energy][s]) {
        hitClap(1.0);
        if(energy >= 3) hitSnare(0.8);
    }

    // ---- DRUM MICRO-VARIATION ----
    // The hat grid is full, so the variation is a hole in the closed hats or a ghost clap
    if(curDrum == 3 && drumVar >= 6 && s == 7) hitClap(0.2);

    // ---- DRUM FILL ----
    if(drumFill > 0 && energy >= 1) {
        if(drumFill == 2) {
            if(s >= 2 && !chPat[energy][s]) hitCh(0.3 + (s $ float) / 16.0 * 0.6);
            if(s >= 8 && s % 2 == 0 && !clpPat[energy][s]) hitClap(0.15 + (s $ float) / 16.0 * 0.25);
            if(s >= 12 && !ohPat[energy][s]) hitOh(0.3 + (s - 12) / 4.0 * 0.5);
        } else {
            if(s >= 12 && !chPat[energy][s]) hitCh(0.3 + (s - 12) / 4.0 * 0.5);
        }
    }

    // ---- ARRANGEMENT ----
    0 => arrLevel;
    if(motifGenerated) arrangement[phraseBar] => arrLevel;
    if(energy < 2) { if(arrLevel > 1) 1 => arrLevel; }

    // ---- ACID BASS (rolling 16ths, 303-style accents and slides) ----
    if(energy >= 1 && arrLevel >= 1 && curBass && motifGenerated) {
        phraseStep % PHRASE_LEN => int bs;
        bassLine[bs] => int bDeg;
        if(bDeg != REST) {
            // Tonic pedal while the tonic is a chord tone, otherwise the chord root
            chordRoot => int bRoot;
            if(chordRoot == 3 || chordRoot == 5) 0 => bRoot;
            // Folded into the psy-bass register (MIDI 31-45, G1-A2)
            note(bRoot, 3) => int rootMidi;
            while(rootMidi > 45) rootMidi - 12 => rootMidi;
            while(rootMidi < 31) rootMidi + 12 => rootMidi;
            rootMidi + note(bRoot + bDeg, 3) - note(bRoot, 3) => int bassMidi;
            bassSld[bs] => bassSlide;
            Std.mtof(bassMidi) => bassFreqT;
            bassMidi => int subMidi;
            while(subMidi > 43) subMidi - 12 => subMidi;
            Std.mtof(subMidi) => bassSubT;
            if(bassFreqC < 1.0) { bassFreqT => bassFreqC; bassSubT => bassSubC; }
            if(bassAcc[bs]) 1.0 => bassPeak; else 0.8 => bassPeak;
            if(phraseStep % 4 == 1) bassPeak * 0.85 => bassPeak; // first 16th after the kick, softer
            1 => bassAtk;
            // Acid "knob": a slow 32-bar sweep a producer would ride by hand
            0.6 + 0.4 * Math.sin(stepCount * 2.0 * Math.PI / 512.0) => float acid;
            if(energy >= 3) acid * 1.2 => acid;
            if(energy >= 3 && arrLevel < 3) acid * 1.35 => acid; // acid answers while the lead rests
            if(bassAcc[bs]) acid * 1.4 => acid;
            if(buildBar >= 0) acid * (1.0 + 1.5 * buildP) => acid;
            if(phraseStep >= 32 && phraseStep < 48) {
                (1800.0 + Math.random2f(0.0, 1200.0)) * acid => bassFiltEnv;
            } else if(phraseStep % 4 == 3) {
                1500.0 * acid => bassFiltEnv;
            } else {
                (700.0 + Math.random2f(0.0, 500.0)) * acid => bassFiltEnv;
            }
        }
    }

    // ---- PAD ----
    if(s == 0 && arrLevel >= 2) {
        voicePad();
        Std.mtof(padVox[0]) => float f0;
        f0 * 0.998 => padOsc1.freq;
        Std.mtof(padVox[1]) => padOsc2.freq;
        Std.mtof(padVox[2]) * 1.002 => padOsc3.freq;
        f0 * 1.0025 => padRootFreq;
        phraseBar % 4 => int barInChord;
        if(barInChord < 2) 0.04 => padGainTarget;
        else if(barInChord == 2) 0.08 => padGainTarget;
        else 0.03 => padGainTarget;
        if(energy >= 3) padGainTarget * 1.3 => padGainTarget;
        500.0 + barInChord * 200.0 => padFiltTarget;
    } else if(arrLevel < 2) {
        0.0 => padGainTarget;
    }

    // ---- LEAD (saw + FM through an enveloped resonant filter) ----
    if(ldGate > 0) {
        ldGate - 1 => ldGate;
        if(ldGate == 0) ldEnv.keyOff();
    }
    if(motifGenerated && arrLevel >= 3) {
        phraseBar / 4 => int motifRep;
        leadDeg(phraseStep, motifRep) => int deg;
        0 => int approach;
        // Rep 3: an approach note a step below the next on-beat target
        if(motifRep == 3 && deg == REST && phraseStep % 4 == 3 && phraseStep < 63) {
            leadDeg(phraseStep + 1, motifRep) => int tgt;
            if(tgt != REST && ((phraseStep + 1) / 4 + phraseRepeat) % 3 == 0) { tgt - 1 => deg; 1 => approach; }
        }
        if(deg != REST) {
            // No modulo fold: keep the contour, transpose toward the nearest root
            deg + chordOffset() => deg;
            5 => int ldOct;
            if(keyEff % 12 >= 6) 4 => ldOct; // keep high keys out of the shrill zone
            // Rep 2: the bar-3 peak note alone jumps an octave
            if(motifRep == 2 && phraseStep == peakStep && (seed + phraseRepeat) % 3 != 0) ldOct + 1 => ldOct;
            note(deg, ldOct) => int ldMidi;
            // A non-chord tone must be a step from the last note, or it becomes a chord tone
            if(!approach && !chordTone(ldMidi) && lastLdMidi > 0 && iabs(ldMidi - lastLdMidi) > 2) {
                [1, -1, 2, -2] @=> int tries[];
                for(0 => int k; k < 4; k++) {
                    if(chordTone(note(deg + tries[k], ldOct))) {
                        deg + tries[k] => deg;
                        note(deg, ldOct) => ldMidi;
                        break;
                    }
                }
            }
            ldMidi => lastLdMidi;
            Std.mtof(ldMidi) => ldFreq;
            ldFreq => ldSaw1.freq;
            ldFreq => ldOsc.freq;
            ldFreq * 1.005 => ldOsc2.freq;
            // FM mod ratio: 3:2 (bell-like) or 2:1 (warm) — varies per rep for color
            ldFreq * 2.0 => float modF;
            if(motifRep == 1) ldFreq * 3.0 => modF;
            else if(motifRep == 2) ldFreq * 1.5 => modF;
            else if(motifRep == 3) ldFreq * 4.0 => modF;
            modF => ldMod.freq;
            2.5 * modF => ldModHz;
            phraseStep % 16 => int localStep;
            0.05 => float ldVel;
            if(localStep % 4 == 0) 0.10 => ldVel;
            else if(localStep % 2 == 0) 0.07 => ldVel;
            if(phraseStep >= 32 && phraseStep < 48) ldVel * 1.3 => ldVel;
            if(phraseStep >= 48) ldVel * 0.7 => ldVel;
            ldVel * 1.7 => ldDry.gain;
            // The filter opens on the climb in bar 3
            if(phraseStep >= 32 && phraseStep < 48) { 1500.0 => ldFiltBase; 5500.0 + Math.random2f(0.0, 1500.0) => ldFiltPeakV; }
            else { 900.0 => ldFiltBase; 3000.0 + Math.random2f(0.0, 1000.0) => ldFiltPeakV; }
            ldFiltPeakV => ldFiltEnvV;
            ldEnv.keyOn();
            if(chordTone(ldMidi)) 3 => ldGate; else 1 => ldGate;
        }
    } else {
        ldEnv.keyOff();
        0 => ldGate;
    }

    // Advance phrase step
    if(motifGenerated) {
        phraseStep + 1 => phraseStep;
        if(phraseStep >= PHRASE_LEN) 0 => phraseStep;
    }

    if(s % 2 == 0) stepDur * 2.0 * swingAmt => now;
    else stepDur * 2.0 * (1.0 - swingAmt) => now;

    stepCount + 1 => stepCount;
}
