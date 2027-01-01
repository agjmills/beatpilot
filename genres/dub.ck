// dub.ck - Beatpilot Dub Engine
// Deep, spacious dub with one-drop rhythm, massive delay throws, and heavy sub bass.
// Inspired by Lee "Scratch" Perry, King Tubby. The FX ARE the instrument.
// Reads state from <run dir>/state (see lib/paths.sh), written by the adapters or the mod.
// Energy (0-3) controls layer density and delay throw intensity.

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
me.dir() + "/../samples/dub/" => string smpDir;
0 => int useSamples;

// ============ CLOCK ============
70.0 => float BPM; // slower than reggae — heavy, ponderous
(60.0 / BPM / 4.0)::second => dur stepDur;
0.55 => float swingAmt; // straighter — dub is more hypnotic than groovy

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
0 => int curArr;
0 => int dropFx;
0 => int building;
0 => int pendEnergy;
0 => int havePend;
0 => int formPos;

// ============ FX STATE (occasional tension/release) ============
0 => int fxType;  // 0=none, 1=hpf_sweep, 2=reverb_wash, 3=delay_swell
0 => int fxBar;
0 => int fxLen;

// ============ INTRO STATE (call to the dancefloor) ============
0 => int introActive;
0 => int introBar;
0 => int introLen;

// ============ BASE EFFECT SETTINGS ============
0.50 => float RV_FB_BASE;
0.40 => float RV_MIX_BASE;
0.50 => float DLY_FB_BASE;   // repeats die over ~3s; swells push to 0.70 max (loop stays < 1)
0.15 => float DLY_WET_BASE;
1.24 => float MASTER_TRIM;

// ============ PHRASE / SONG STRUCTURE ============
// Chord progression: 4 chords, each lasts 2 bars, played twice per 16-bar phrase (a substitution only colours the second time)
// Progression degrees index the 7-note harmony scale (hScales) — see realChord()
// i-iv vamp, i-bVII-iv-i, i-bVI-iv-bVII, i-iv-bVI-v
[[0, 3, 0, 3], [0, 6, 3, 0], [0, 5, 3, 6], [0, 3, 5, 4]] @=> int progs[][];
0 => int progIdx;
0 => int chordIdx;
0 => int chordRoot;
0 => int phraseBar;
0 => int phraseRepeat;
int chordSub[4];

// ============ SCALES ============
// Melody/bass scales: minor pentatonic, phrygian, harmonic minor, natural minor
[[0,3,5,7,10], [0,1,3,5,7,8,10], [0,2,3,5,7,8,11], [0,2,3,5,7,8,10]] @=> int scales[][];
// Harmony scales (7-note parent each chord is stacked in) — pentatonic borrows aeolian
[[0,2,3,5,7,8,10], [0,1,3,5,7,8,10], [0,2,3,5,7,8,11], [0,2,3,5,7,8,10]] @=> int hScales[][];

// Floor division / modulo that behave for negative degrees (below the root)
fun int fDiv(int a, int b) { if(a >= 0) return a / b; return -((-a + b - 1) / b); }
fun int fMod(int a, int b) { return a - fDiv(a, b) * b; }
fun int iabs(int a) { if(a < 0) return -a; return a; }

fun float jitter(int n) {
    (n * 1103515245 + 12345) & 0x7fffffff => int h;
    return ((h >> 8) % 1001 - 500) / 10000.0;
}

// Map a progression degree onto a real triad for the current scale:
// no diminished/augmented chords, and pentatonic roots must be pentatonic notes
fun int realChord(int d) {
    fMod(d, 7) => d;
    if(scaleType == 0) { if(d == 5) return 2; if(d == 1) return 4; }   // bVI -> bIII, ii° -> v
    if(scaleType == 1) { if(d == 4) return 1; if(d == 2) return 5; }   // v° -> bII (phrygian dread)
    if(scaleType == 2) { if(d == 6) return 4; if(d == 2) return 5; if(d == 1) return 4; } // vii°/III+/ii° -> V/VI
    if(scaleType == 3) { if(d == 1) return 4; }
    return d;
}
// Semitone (above key) of harmony-scale degree d
fun int hSemi(int d) { hScales[scaleType] @=> int h[]; return h[fMod(d, 7)] + 12 * fDiv(d, 7); }
// Semitone of melody-scale degree d (any sign)
fun int mSemi(int d) { scales[scaleType] @=> int scl[]; return scl[fMod(d, scl.cap())] + 12 * fDiv(d, scl.cap()); }
// Melody-scale index of the current chord root, folded so chords above a tritone sit below the tonic
fun int rootIdx() {
    hSemi(chordRoot) => int rs;
    scales[scaleType] @=> int scl[];
    for(0 => int i; i < scl.cap(); i++) {
        if(scl[i] == rs) { if(rs > 6) return i - scl.cap(); return i; }
    }
    return 0;
}
fun int isChordTone(int m) {
    for(0 => int i; i < 3; i++) if(fMod(m - key - hSemi(chordRoot + i * 2), 12) == 0) return 1;
    return 0;
}
fun int inScale(int m) {
    hScales[scaleType] @=> int h[];
    for(0 => int i; i < 7; i++) if(fMod(m - key - h[i], 12) == 0) return 1;
    return 0;
}
fun int clashes(int m) {
    for(0 => int i; i < 3; i++) {
        fMod(m - key - hSemi(chordRoot + i * 2), 12) => int iv;
        if(iv == 1 || iv == 11 || iv == 6) return 1;
    }
    return 0;
}
// Move to the nearest chord tone, never landing on pitch class `avoid` (the note just played).
// force = 0 leaves a non-clashing passing note alone.
fun int snapToChord(int m, int avoid, int force) {
    if(isChordTone(m)) return m;
    if(!force && !clashes(m)) return m;
    for(1 => int d; d < 6; d++) {
        if(isChordTone(m - d) && fMod(m - d, 12) != avoid) return m - d;
        if(isChordTone(m + d) && fMod(m + d, 12) != avoid) return m + d;
    }
    return m;
}
fun int fold(int m, int lo, int span) {
    while(m < lo) m + 12 => m;
    while(m >= lo + span) m - 12 => m;
    return m;
}
// The octave of m inside [lo, hi] nearest `near` (lowest when near < 0): keeps leaps small
fun int pickOct(int m, int lo, int hi, int near) {
    lo + fMod(m - lo, 12) => int a;
    if(near < 0 || a + 12 > hi) return a;
    if(iabs(near - a) <= iabs(near - (a + 12))) return a;
    return a + 12;
}

// Lead motif: 4-bar phrase (64 steps) — sparse melodica, delay fills the space
-99 => int REST; // rest sentinel (negative degrees are real notes below the root)
50 => int BFIFTH; // bass roles resolved from the harmony, not the melody scale
60 => int BOCT;
64 => int PHRASE_LEN;
64 => int LEAD_LO;
84 => int LEAD_HI;
28 => int BASS_LO;
47 => int BASS_HI;
int motif[64];
int bassLine[64];
int bassLen[64];    // bass note length in steps (dub bass is rhythm: notes AND gaps)
int delayThrow[64]; // 1 = throw this note into the dub delay
int dropCand[64];   // lead notes that rep 1 may drop (never bar 1 of the motif, never the resolution)
0 => int dropN;
0 => int peakStep;  // bar 3 peak note, the one rep 2 lifts an octave
0 => int motifGenerated;
0 => int phraseStep;

// Arrangement mask: 0=minimal, 1=bass+drums, 2=+pad/skank, 3=+melodica
int arrangement[16];
// Mixing-desk mutes (energy >= 2): 0=none, 1=drums out (bass + echoes), 2=bass out (drums + echoes)
int dubMute[16];
[[0,0,0,0, 0,0,0,1, 0,0,0,0, 0,0,0,2],
 [0,0,0,2, 0,0,0,0, 0,0,0,2, 0,0,1,0],
 [0,0,0,0, 0,0,0,2, 0,0,1,1, 0,0,0,2],
 [0,0,0,0, 0,0,0,1, 0,0,0,0, 0,0,1,2]] @=> int muteTpl[][];

// Form over five passes: statement, development, breakdown, return, version.
// Arrangement levels and drum levels (0 out, 1 tops, 2 one-drop, 3 full) in four-bar blocks.
[[1,1,1,1, 2,2,2,2, 3,3,3,3, 2,2,2,2],
 [2,2,2,2, 3,3,3,3, 2,2,2,2, 3,3,3,3],
 [1,1,1,1, 3,3,3,3, 2,2,2,2, 2,2,2,2],
 [3,3,3,3, 3,3,3,3, 2,2,2,2, 3,3,3,3],
 [2,2,2,2, 1,1,1,1, 2,2,2,2, 1,1,2,2]] @=> int formArr[][];
[[2,2,2,2, 3,3,3,3, 3,3,3,3, 3,3,3,3],
 [3,3,3,3, 3,3,3,3, 3,3,3,3, 3,3,3,3],
 [1,1,1,1, 1,1,1,1, 1,1,1,1, 1,1,1,0],
 [3,3,3,3, 3,3,3,3, 3,3,3,3, 3,3,3,3],
 [3,3,3,3, 2,2,2,2, 3,3,3,3, 2,2,3,3]] @=> int formDrum[][];
int drumLv[16];

fun void setMutes() {
    (seed + phraseRepeat) % muteTpl.cap() => int mt;
    for(0 => int i; i < 16; i++) muteTpl[mt][i] => dubMute[i];
    // The desk only gets played in the development and the version
    if(formPos == 0 || formPos == 2 || formPos == 3) for(0 => int i; i < 16; i++) 0 => dubMute[i];
}

fun void setArrangement() {
    phraseRepeat % 5 => formPos;
    for(0 => int i; i < 16; i++) { formArr[formPos][i] => arrangement[i]; formDrum[formPos][i] => drumLv[i]; }
    // Later cycles bring the pad in a block earlier
    if(formPos == 0 && phraseRepeat >= 5) for(0 => int i; i < 4; i++) 2 => arrangement[i];
}

fun void setBass(int pos, int deg, int len) { deg => bassLine[pos]; len => bassLen[pos]; }

fun void generateMotif() {
    seed => int s;
    for(0 => int i; i < PHRASE_LEN; i++) {
        REST => motif[i];
        REST => bassLine[i];
        0 => bassLen[i];
        0 => delayThrow[i];
    }
    scales[scaleType].cap() => int sLen;

    // --- CELL ---
    int cellDeg[3];
    int cellPos[3];
    0 => cellDeg[0];
    [1, 2, -1, 2, 1, -2] @=> int leaps[];
    leaps[s % leaps.cap()] => int leap1;
    leap1 => cellDeg[1];
    [-1, 0, 1, -1, 0] @=> int resolves[];
    cellDeg[1] + resolves[(s / 7) % resolves.cap()] => cellDeg[2];
    // The third note must differ from both others: no repeated note, no neighbour wobble
    if(cellDeg[2] == cellDeg[1] || cellDeg[2] == cellDeg[0]) {
        if(leap1 > 0) cellDeg[1] + 1 => cellDeg[2]; else cellDeg[1] - 1 => cellDeg[2];
    }

    // Dub cell rhythm: spacious (0,6,12) family — the delay echoes fill the gaps
    [[0, 6, 12], [0, 6, 10], [2, 8, 14], [0, 8, 14], [0, 4, 10]] @=> int cellRhythms[][];
    cellRhythms[(s / 11) % cellRhythms.cap()] @=> int cR[];
    cR[0] => cellPos[0]; cR[1] => cellPos[1]; cR[2] => cellPos[2];

    (s / 13) % 3 => int varType;

    // Bar 1: state the cell; throw the last note
    for(0 => int i; i < 3; i++) cellDeg[i] => motif[cellPos[i]];
    1 => delayThrow[cellPos[2]];

    // Bar 2: varied cell (transpose a 3rd / invert / retrograde)
    int v[3];
    if(varType == 0) { for(0 => int i; i < 3; i++) cellDeg[i] + 2 => v[i]; }
    else if(varType == 1) { for(0 => int i; i < 3; i++) cellDeg[0] - (cellDeg[i] - cellDeg[0]) => v[i]; }
    else { for(0 => int i; i < 3; i++) cellDeg[2 - i] => v[i]; }
    for(0 => int i; i < 3; i++) v[i] => motif[16 + cellPos[i]];
    1 => delayThrow[16 + cellPos[1]];

    // Bar 3: the cell twice — higher, then original with an approach note from below
    for(0 => int i; i < 3; i++) cellDeg[i] + 2 => motif[32 + cellPos[i] / 2];
    40 + cellPos[0] / 2 => int cell2;
    if(motif[cell2 - 1] == REST) cellDeg[0] - 1 => motif[cell2 - 1];
    for(0 => int i; i < 3; i++) cellDeg[i] => motif[40 + cellPos[i] / 2];
    1 => delayThrow[40 + cellPos[2] / 2];

    // Bar 4: half the cell, then resolve to the root and let the echo carry it
    cellDeg[0] => motif[48 + cellPos[0]];
    cellDeg[1] => motif[48 + cellPos[0] + 3];
    0 => motif[56];
    1 => delayThrow[56];

    0 => dropN;
    for(16 => int i; i < 56; i++) if(motif[i] != REST) { i => dropCand[dropN]; dropN + 1 => dropN; }
    32 => peakStep;
    for(32 => int i; i < 48; i++) if(motif[i] != REST && motif[i] > motif[peakStep]) i => peakStep;

    // --- BASS: the riddim. A one-bar figure from the cell, repeated relentlessly ---
    // Roles: 0=root, 1=cell[1], 2=cell[2], 3=fifth, 4=octave
    [[0,4, 6,2, 8,3, 12,2, 14,2],
     [2,3, 6,1, 8,4, 12,2, 14,2],
     [0,6, 7,1, 8,4, 12,2, 14,1],
     [0,2, 3,2, 6,2, 8,4, 14,2]] @=> int bRhy[][];   // pairs: step, length
    [[0, 1, 0, 3, 2],
     [0, 1, 0, 3, 2],
     [0, 1, 3, 0, 4],
     [0, 1, 2, 0, 3]] @=> int bRole[][];   // beats 1 and 3 always root or fifth
    (s / 17) % bRhy.cap() => int bt;
    int roleDeg[5];
    0 => roleDeg[0]; cellDeg[1] => roleDeg[1]; cellDeg[2] => roleDeg[2];
    BFIFTH => roleDeg[3]; BOCT => roleDeg[4];
    for(0 => int n; n < 5; n++) {
        bRhy[bt][n * 2] => int pos; bRhy[bt][n * 2 + 1] => int len;
        bRole[bt][n] => int role;
        roleDeg[role] => int d;
        if(role == 1 || role == 2) 1 => len;   // cell tones are passing notes
        // The one-bar figure repeats unchanged; the pickups below are the only new notes
        for(0 => int b; b < 64; b + 16 => b) setBass(b + pos, d, len);
    }
    for(32 => int b; b < 64; b + 16 => b) {
        if(bassLine[b + 14] != REST) 1 => bassLen[b + 14];
        if(b == 32) setBass(b + 15, cellDeg[1], 1); else setBass(b + 15, -1, 1);
    }

    setArrangement();
    setMutes();

    0 => phraseStep;
    1 => motifGenerated;
}

// ============ TRANSITION STATE ============
0 => int transition;
0 => int transitionBars;

// ============ MASTER BUS ============
Gain masterL => HPF fxHPFL => Dyno limL => dac.left;
Gain masterR => HPF fxHPFR => Dyno limR => dac.right;
20.0 => fxHPFL.freq; 0.7 => fxHPFL.Q;
20.0 => fxHPFR.freq; 0.7 => fxHPFR.Q;
limL.limit(); 0.7 => limL.thresh; 5::ms => limL.attackTime; 100::ms => limL.releaseTime;
limR.limit(); 0.7 => limR.thresh; 5::ms => limR.attackTime; 100::ms => limR.releaseTime;
0.0 => masterL.gain; 0.0 => masterR.gain;

// Cutoff moves are targets; mixShred glides the real cutoff every millisecond
20.0 => float hpfTarget;
20.0 => float hpfCur;
0.0 => float hpfSlew;
fun void setHPF(float f) { f => hpfCur; f => fxHPFL.freq; f => fxHPFR.freq; }
fun void hpfTo(float f, float tauMs) { f => hpfTarget; 1.0 - Math.exp(-1.0 / tauMs) => hpfSlew; }
hpfTo(20.0, 40.0);

// ============ REVERB (send bus) ============
// Pad, lead, rim and skank feed it; kick and sub never do. Dark and splashy.
Gain rvSend => HPF rvHP => Gain rvIn;
220.0 => rvHP.freq;
DelayL rv1; DelayL rv2; DelayL rv3; DelayL rv4;
LPF rvF1; LPF rvF2; LPF rvF3; LPF rvF4;
Gain rvFb1; Gain rvFb2; Gain rvFb3; Gain rvFb4;
Gain rvMixL => masterL;
Gain rvMixR => masterR;
rvIn => rv1; rvIn => rv2; rvIn => rv3; rvIn => rv4;
// Each tap damps inside its loop and cross-feeds the next; the wet is taken outside the loop
rv1 => rvF1 => rvFb1 => rv3;
rv2 => rvF2 => rvFb2 => rv4;
rv3 => rvF3 => rvFb3 => rv1;
rv4 => rvF4 => rvFb4 => rv2;
rvF1 => rvMixL; rvF3 => rvMixL; rvF2 => rvMixR; rvF4 => rvMixR;
0.2::second => rv1.max; 0.1573::second => rv1.delay;
0.3::second => rv2.max; 0.2531::second => rv2.delay;
0.4::second => rv3.max; 0.3347::second => rv3.delay;
0.5::second => rv4.max; 0.4219::second => rv4.delay;
2400.0 => rvF1.freq; 2000.0 => rvF2.freq;
1700.0 => rvF3.freq; 1500.0 => rvF4.freq;
fun void setRvFb(float f) {
    f => rvFb1.gain; f * 0.96 => rvFb2.gain; f * 0.88 => rvFb3.gain; f * 0.80 => rvFb4.gain;
}
fun void setRvMix(float g) { g => rvMixL.gain; g => rvMixR.gain; }
setRvFb(RV_FB_BASE);
setRvMix(RV_MIX_BASE);

// ============ DUB DELAY THROW BUS (ping-pong) ============
// Wet is tapped before the feedback gain so echo level and tail length stay independent.
Gain delaySend => DelayL dlyL;
dlyL => LPF dlyLPL => HPF dlyHPL => Gain dlyFbL => Dyno tapeL => DelayL dlyR;
dlyR => LPF dlyLPR => HPF dlyHPR => Gain dlyFbR => Dyno tapeR => dlyL;
dlyHPL => Gain dlyWetL => masterL;
dlyHPR => Gain dlyWetR => masterR;
dlyWetL => Gain dlyToRv => rvSend;
dlyWetR => dlyToRv;
0.3 => dlyToRv.gain;
(stepDur * 6) => dlyL.max; (stepDur * 3) => dlyL.delay;   // dotted eighth: the classic tape-echo throw
(stepDur * 6) => dlyR.max; (stepDur * 3) => dlyR.delay;
3500.0 => dlyLPL.freq; 3500.0 => dlyLPR.freq;   // echoes get darker with each repeat
300.0 => dlyHPL.freq; 300.0 => dlyHPR.freq;     // and thinner — no mud building under the sub
// Tape: a soft limiter in the loop lets the swell ride to the edge of runaway
0.35 => tapeL.thresh; 0.3 => tapeL.slopeAbove; 1.0 => tapeL.slopeBelow; 3::ms => tapeL.attackTime; 80::ms => tapeL.releaseTime;
0.35 => tapeR.thresh; 0.3 => tapeR.slopeAbove; 1.0 => tapeR.slopeBelow; 3::ms => tapeR.attackTime; 80::ms => tapeR.releaseTime;
fun void setDlyFb(float f) { f => dlyFbL.gain; f => dlyFbR.gain; }
setDlyFb(DLY_FB_BASE);
0.0 => dlyWetL.gain; 0.0 => dlyWetR.gain;
DLY_WET_BASE => float dlyWetTarget;

// ============ SAMPLE BUFFERS ============
// Each sample runs through an ADSR so its tail is cut to a drum-length hit.
// The *_K factors match each sample to its synth voice's level.
SndBuf smpKick => ADSR smpKickEnv => Gain smpKickG;
SndBuf smpRim => ADSR smpRimEnv => Gain smpRimG;
SndBuf smpHat => ADSR smpHatEnv => Gain smpHatG;
SndBuf smpHatOpen => ADSR smpOhEnv => Gain smpOhG;
SndBuf smpShaker => ADSR smpShakerEnv => Gain smpShakerG => Pan2 pPerc;
SndBuf smpCow => ADSR smpCowEnv => Gain smpCowG => pPerc;
SndBuf smpTamb => ADSR smpTambEnv => Gain smpTambG => pPerc;
pPerc.left => masterL; pPerc.right => masterR;
0.35 => pPerc.pan;
smpShakerEnv.set(0.5::ms, 1::ms, 1.0, 40::ms);
smpCowEnv.set(0.5::ms, 1::ms, 1.0, 120::ms);
smpTambEnv.set(0.5::ms, 1::ms, 1.0, 60::ms);
0.0 => smpShakerG.gain; 0.0 => smpCowG.gain; 0.0 => smpTambG.gain;
smpCowG => Gain cowToDelay => delaySend;
0.0 => cowToDelay.gain;
smpKickEnv.set(0.5::ms, 1::ms, 1.0, 60::ms);
smpRimEnv.set(0.5::ms, 1::ms, 1.0, 90::ms);
smpHatEnv.set(0.5::ms, 1::ms, 1.0, 30::ms);
smpOhEnv.set(0.5::ms, 1::ms, 1.0, 140::ms);
0.0 => smpKickG.gain; 0.0 => smpRimG.gain; 0.0 => smpHatG.gain; 0.0 => smpOhG.gain;
2.6 => float SMP_KICK_K;
3.2 => float SMP_RIM_K;
38.5 => float SMP_HAT_K;
30.0 => float SMP_OH_K;
2.2 => float SMP_SKANK_K;

FileIO smpTest;
if(smpTest.open(smpDir + "kick.wav", FileIO.READ)) {
    smpTest.close();
    smpKick.read(smpDir + "kick.wav");
    smpRim.read(smpDir + "rimshot.wav");
    smpHat.read(smpDir + "hat_closed.wav");
    smpHatOpen.read(smpDir + "hat_open.wav");
    smpShaker.read(smpDir + "shaker.wav");
    smpCow.read(smpDir + "cowbell.wav");
    smpTamb.read(smpDir + "tambourine.wav");
    smpShaker.samples() => smpShaker.pos;
    smpCow.samples() => smpCow.pos;
    smpTamb.samples() => smpTamb.pos;
    smpKick.samples() => smpKick.pos;
    smpRim.samples() => smpRim.pos;
    smpHat.samples() => smpHat.pos;
    smpHatOpen.samples() => smpHatOpen.pos;
    1 => useSamples;
    <<< "Beatpilot [dub]: samples loaded" >>>;
} else {
    <<< "Beatpilot [dub]: no samples found, using synthesis" >>>;
}

// ============ KICK ============
// Dub kick: very deep and round. A shred per hit sweeps pitch and amplitude.
SinOsc kickOsc => LPF kickLPF => Gain kickG => Pan2 pKick;
pKick.left => masterL; pKick.right => masterR;
0.0 => kickOsc.gain;
250.0 => kickLPF.freq;
0.4 => kickG.gain;
smpKickG => pKick;
Shred @ kickShred;

Noise kickClick => BPF kickClickBP => ADSR kickClickEnv => kickG;
2500.0 => kickClickBP.freq; 1.2 => kickClickBP.Q;
kickClickEnv.set(0.3::ms, 12::ms, 0.0, 5::ms);
0.2 => kickClick.gain;

// One-drop (kick on steps 4 and 12) at energy 1-2; steppers (every beat) at energy 3
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0],
 [1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0]] @=> int kPat[][];

// ============ VELOCITY MAPS ============
// Kick: steps 4 and 12 are the one-drop — HARD. Everything else ghost-level.
[0.7, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.7, 0.0, 0.0, 0.0, 0.9, 0.0, 0.0, 0.0] @=> float kickVel[];
// Hat: off-beat accents, ghost on downbeats — dub hats are felt not heard
[0.3, 0.2, 0.8, 0.3, 0.3, 0.2, 0.9, 0.3, 0.3, 0.2, 0.8, 0.3, 0.3, 0.2, 0.9, 0.4] @=> float hatVel[];
// Rim: one-drop accents
[0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.9, 0.0, 0.0, 0.0] @=> float snrVel[];

// ============ CLOSED HAT ============
// Dub hats: eighths, off-beats accented by hatVel
Noise chN => HPF chHP => ADSR chEnv => Gain chG => Pan2 pHat;
pHat.left => masterL; pHat.right => masterR;
smpHatG => pHat;
-0.25 => pHat.pan;
7000.0 => chHP.freq;
chEnv.set(0.3::ms, 30::ms, 0.0, 8::ms);
0.0 => chG.gain;

[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0],
 [1,0,1,0,1,0,1,0,1,0,1,0,1,0,1,0],
 [1,0,1,0,1,0,1,0,1,0,1,0,1,0,1,1]] @=> int chPat[][];

// ============ OPEN HAT ============
Noise ohN => BPF ohBP => ADSR ohEnv => Gain ohG => Pan2 pOh;
pOh.left => masterL; pOh.right => masterR;
smpOhG => pOh;
0.25 => pOh.pan;
8000.0 => ohBP.freq; 1.2 => ohBP.Q;
ohEnv.set(1::ms, 180::ms, 0.02, 120::ms);
0.0 => ohG.gain;

[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1],
 [0,0,0,0,0,0,1,0,0,0,0,0,0,0,1,0]] @=> int ohPat[][];

// ============ RIM / SPRING ============
// Dub snare: rimshot-like, layered with the kick (one-drop).
// Synth and sample both land on rimBus, which feeds the speakers, the delay throw, the spring and the reverb.
Gain rimBus => Pan2 pRim;
pRim.left => masterL; pRim.right => masterR;
Noise snrN => BPF snrBP => ADSR snrEnv => Gain snrG => rimBus;
smpRimG => rimBus;
1800.0 => snrBP.freq; 2.5 => snrBP.Q;
snrEnv.set(0.3::ms, 45::ms, 0.0, 15::ms);
0.0 => snrG.gain;
rimBus => Gain snrToDelay => delaySend;
0.0 => snrToDelay.gain;
rimBus => rvSend;
// Spring tank: a long chain of first-order all-passes in a feedback loop, band-passed.
// The frequency-dependent delay makes every hit chirp instead of buzz.
rimBus => Gain springIn;
Noise crashN => ADSR crashEnv => springIn;
crashEnv.set(1::ms, 70::ms, 0.0, 120::ms);
0.0 => crashN.gain;
Gain springSumL; Gain springSumR;
PoleZero spL[12]; PoleZero spR[12];
springIn => springSumL => spL[0];
springIn => springSumR => spR[0];
for(0 => int i; i < 12; i++) {
    spL[i].allpass(0.66); spR[i].allpass(0.62);
    if(i > 0) { spL[i - 1] => spL[i]; spR[i - 1] => spR[i]; }
}
spL[11] => BPF springBPL => Gain springOutL => masterL;
spR[11] => BPF springBPR => Gain springOutR => masterR;
spL[11] => DelayL spDL => Gain spFbL => springSumL;
spR[11] => DelayL spDR => Gain spFbR => springSumR;
0.04::second => spDL.max; 0.022::second => spDL.delay;
0.04::second => spDR.max; 0.026::second => spDR.delay;
0.55 => spFbL.gain; 0.55 => spFbR.gain;
1700.0 => springBPL.freq; 0.8 => springBPL.Q;
1700.0 => springBPR.freq; 0.8 => springBPR.Q;
0.6 => springIn.gain; 0.55 => springOutL.gain; 0.55 => springOutR.gain;

// Rim on steps 4 and 12 — layered with the kick for the one-drop; energy 0 keeps a rim so the fade is heard
[[0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0]] @=> int snrPat[][];

// ============ SUB BASS ============
// Dub sub bass: THE foundation. Deep sine, heaviest bass in any genre.
// Sine pair = the weight; TriOsc layer = odd harmonics so the line is audible on small speakers.
// ADSR gates every note: dub bass is as much about the gaps as the notes.
SinOsc bassOsc1 => LPF bassF => ADSR bassEnv => Gain bassG => Pan2 pBass;
pBass.left => masterL; pBass.right => masterR;
SinOsc bassOsc2 => bassF;
TriOsc bassTri => bassF;
0.6 => bassOsc1.gain; 0.55 => bassOsc2.gain; 0.22 => bassTri.gain;
350.0 => bassF.freq; 1.2 => bassF.Q;
bassEnv.set(6::ms, 120::ms, 0.85, 70::ms);
0.125 => bassG.gain;
350.0 => float bassFiltTarget;
0 => int bassRemain; // steps left on the current bass note
0.0 => float bassDriftPhase;
-1 => int lastBassMidi;
0.0 => float bassDuck;

// ============ MELODICA / ORGAN LEAD ============
// SinOsc + TriOsc layered for a reedy, organ-like tone — NOT Rhodes, NOT FM
// Breathy, simple. Gets thrown into delay.
SinOsc ldSin1 => LPF ldF => ADSR ldEnv => Gain ldDry => Pan2 pLead;
pLead.left => masterL; pLead.right => masterR;
SinOsc ldSin2 => ldF; // detuned pair
TriOsc ldTri1 => ldF;
TriOsc ldTri2 => ldF; // detuned pair
0.4 => ldSin1.gain; 0.35 => ldSin2.gain;
0.25 => ldTri1.gain; 0.2 => ldTri2.gain;
3600.0 => ldF.freq; 1.2 => ldF.Q;
ldEnv.set(14::ms, 150::ms, 0.55, 220::ms);
0.0 => ldDry.gain;
3600.0 => float ldFiltTarget;
-1 => int lastLeadMidi;
0.0 => float ldDriftPhase;
0 => int ldRemain; // steps left on the current lead note

// Lead feeds the delay throw bus (selectively — via delayThrow array) and the reverb
ldDry => Gain ldToDelay => delaySend;
0.12 => ldToDelay.gain;
ldDry => Gain ldToRv => rvSend;
0.6 => ldToRv.gain;

// ============ PAD ============
// Dark, minor pad — detuned TriOsc pairs through dark filter, split left and right
TriOsc padL1 => LPF padFL => Gain padGL => Pan2 pPadL;
SinOsc padL2 => padFL;
TriOsc padL3 => padFL;
TriOsc padR1 => LPF padFR => Gain padGR => Pan2 pPadR;
SinOsc padR2 => padFR;
TriOsc padR3 => padFR;
pPadL.left => masterL; pPadL.right => masterR;
pPadR.left => masterL; pPadR.right => masterR;
-0.4 => pPadL.pan; 0.4 => pPadR.pan;
padGL => rvSend; padGR => rvSend;
0.125 => padL1.gain; 0.15 => padL2.gain; 0.1 => padL3.gain;
0.125 => padR1.gain; 0.15 => padR2.gain; 0.1 => padR3.gain;
600.0 => padFL.freq; 600.0 => padFR.freq; 1.2 => padFL.Q; 1.2 => padFR.Q; // dark but above the sub
0.0 => padGL.gain; 0.0 => padGR.gain;
0.0 => float padGainTarget;
600.0 => float padFiltTarget;
0.0 => float padLfoPhase;
float padFreqT[3];
float padFreqC[3];

// ============ SKANK GUITAR ============
// Short, choppy chord hits on off-beats — the "chick-a chick-a" rhythm.
// Sample skanks are repitched to the chord root; with no sample of the right quality within
// reach, the synth chord (root/3rd/5th) plays instead.
Gain skankBus => Pan2 pSkank;
pSkank.left => masterL; pSkank.right => masterR;
0.3 => pSkank.pan;
Mandolin skankSynth => ADSR skankChop => LPF skankFilt => Gain skankG => skankBus;
Mandolin skankSynth2 => skankChop;
Mandolin skankSynth3 => skankChop;
skankBus => Gain skankToDelay => delaySend;
0.0 => skankToDelay.gain;
skankBus => Gain skankToRv => rvSend;
0.8 => skankToRv.gain;
skankChop.set(0.5::ms, 60::ms, 0.0, 15::ms);
6500.0 => skankFilt.freq; 0.8 => skankFilt.Q;
0.32 => skankG.gain;
// Guitar samples: D minor, F major, E flat major, B flat major
SndBuf smpSkank[4];
[2, 5, 3, 10] @=> int skRoot[];
[1, 0, 0, 0] @=> int skMinor[];
ADSR smpSkankEnv => Gain smpSkankG => skankBus;
smpSkankEnv.set(0.5::ms, 1::ms, 1.0, 40::ms);
0.0 => smpSkankG.gain;
0 => int useSkankSamples;

FileIO skTest;
if(skTest.open(smpDir + "skank_dminor.wav", FileIO.READ)) {
    skTest.close();
    smpSkank[0].read(smpDir + "skank_dminor.wav");
    smpSkank[1].read(smpDir + "skank_fmajor.wav");
    smpSkank[2].read(smpDir + "skank_eflat.wav");
    smpSkank[3].read(smpDir + "skank_a.wav");
    for(0 => int i; i < 4; i++) {
        smpSkank[i] => smpSkankEnv;
        smpSkank[i].samples() => smpSkank[i].pos;
    }
    1 => useSkankSamples;
    <<< "Beatpilot [dub]: guitar skanks loaded" >>>;
}

// Skank on every off-beat (steps 2, 6, 10, 14) — gated by the arrangement like a desk mute
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0],
 [0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0]] @=> int skankPat[][];

// ============ ORGAN BUBBLE ============
// Quiet drawbar organ on the off-beat sixteenths, under the skank
SinOsc orgA => ADSR orgEnv => LPF orgF => Gain orgG => Pan2 pOrg;
SinOsc orgB => orgEnv; SinOsc orgC => orgEnv; SinOsc orgD => orgEnv;
pOrg.left => masterL; pOrg.right => masterR;
-0.3 => pOrg.pan;
orgG => Gain orgToRv => rvSend;
0.5 => orgToRv.gain;
0.5 => orgA.gain; 0.3 => orgB.gain; 0.25 => orgC.gain; 0.12 => orgD.gain;
orgEnv.set(3::ms, 70::ms, 0.0, 40::ms);
2200.0 => orgF.freq; 1.0 => orgF.Q;
0.0 => orgG.gain;
0.17 => float ORG_LVL;
0.0 => float orgPhase;
[0, 4, 2, 4] @=> int orgDeg[];
[0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1] @=> int orgPatHi[];
[0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1] @=> int orgPatLo[];

// ============ RISER / FX ============
Noise riserN => BPF riserBP => Gain riserG => Pan2 pRiser;
SinOsc sirenOsc => riserG;
0.5 => sirenOsc.gain;
300.0 => sirenOsc.freq;
riserG => Gain riserToDelay => delaySend;
0.4 => riserToDelay.gain;
pRiser.left => masterL; pRiser.right => masterR;
500.0 => riserBP.freq; 4.0 => riserBP.Q;
0.0 => riserG.gain;
500.0 => float riserFreqTarget;

SinOsc impactOsc => Gain impactG => pBass;
0.0 => impactOsc.gain;
0.0 => impactG.gain;

// ============ VOICE TRIGGERS ============
fun void offAfter(ADSR e, float t) { t::ms => now; e.keyOff(); }

fun void kickRun(float vel) {
    0.0 => float t;
    while(t < 250.0) {
        46.0 + 150.0 * Math.exp(-t / 11.0) => float f;
        f => kickOsc.freq;
        f * 3.0 => kickLPF.freq;
        1.0 => float att; if(t < 1.5) t / 1.5 => att;
        vel * att * Math.exp(-t / 55.0) => kickOsc.gain;
        if(t >= 110.0) smpKickEnv.keyOff();
        1::ms => now;
        t + 1.0 => t;
    }
    0.0 => kickOsc.gain;
}

fun void hitKick(float vel) {
    if(kickShred != null && !kickShred.done()) kickShred.exit();
    0.0 => float synth;
    if(useSamples) {
        0 => smpKick.pos;
        vel * SMP_KICK_K => smpKickG.gain;
        smpKickEnv.keyOn();
        vel * 0.5 => synth;
    } else {
        vel * 0.9 => synth;
    }
    vel * 0.2 => kickClick.gain;
    kickClickEnv.keyOn();
    1.0 => bassDuck;
    spork ~ kickRun(synth) @=> kickShred;
}

fun void hitHat(float v) {
    0.03 + 0.15 * v => float lvl;
    if(useSamples) {
        0 => smpHat.pos; lvl * SMP_HAT_K => smpHatG.gain;
        smpHatEnv.keyOn(); spork ~ offAfter(smpHatEnv, 60.0);
    } else {
        lvl => chG.gain; chEnv.keyOn();
    }
}

// Sample-only colour percussion
fun void hitShaker(float v) {
    if(!useSamples) return;
    0 => smpShaker.pos; v * 0.7 => smpShakerG.gain;
    smpShakerEnv.keyOn(); spork ~ offAfter(smpShakerEnv, 90.0);
}
fun void hitCowbell(float v, float amt) {
    if(!useSamples) return;
    0 => smpCow.pos; v * 3.8 => smpCowG.gain;
    smpCowEnv.keyOn(); spork ~ offAfter(smpCowEnv, 220.0);
    amt => cowToDelay.gain;
}
fun void hitTamb(float v) {
    if(!useSamples) return;
    0 => smpTamb.pos; v * 1.8 => smpTambG.gain;
    smpTambEnv.keyOn(); spork ~ offAfter(smpTambEnv, 150.0);
}

fun void hitOrgan(int step, float v) {
    Std.mtof(fold(key + hSemi(chordRoot + orgDeg[(step / 4) % 4]), 55, 12)) => float f;
    f => orgA.freq; f * 1.003 => orgB.freq; f * 2.0 => orgC.freq; f * 3.0 => orgD.freq;
    v * ORG_LVL => orgG.gain;
    orgEnv.keyOn(); spork ~ offAfter(orgEnv, 90.0);
}

fun void hitOpen(float v) {
    0.022 + 0.11 * v => float lvl;
    if(useSamples) {
        0 => smpHatOpen.pos; lvl * SMP_OH_K => smpOhG.gain;
        smpOhEnv.keyOn(); spork ~ offAfter(smpOhEnv, 200.0);
    } else {
        lvl => ohG.gain; ohEnv.keyOn();
    }
}

fun void hitCrash(float v) {
    v => crashN.gain;
    crashEnv.keyOn();
    spork ~ offAfter(crashEnv, 40.0);
}

// amt: how much of the hit is thrown into the delay
fun void hitRim(float v, float amt) {
    v * 0.55 => float lvl;
    if(useSamples) {
        0 => smpRim.pos; lvl * SMP_RIM_K => smpRimG.gain;
        smpRimEnv.keyOn(); spork ~ offAfter(smpRimEnv, 80.0);
    } else {
        lvl => snrG.gain; snrEnv.keyOn();
    }
    amt => snrToDelay.gain;
}

// Synth skank chord around middle C, or a repitched sample of the right quality
fun void hitSkank(float v) {
    fMod(hSemi(chordRoot + 2) - hSemi(chordRoot), 12) => int third;
    fMod(key + hSemi(chordRoot), 12) => int rootPc;
    -1 => int pick;
    99 => int bestShift;
    if(useSkankSamples) {
        for(0 => int i; i < 4; i++) {
            if(skMinor[i] == (third == 3)) {
                fMod(rootPc - skRoot[i] + 6, 12) - 6 => int sh;
                if(iabs(sh) < iabs(bestShift)) { i => pick; sh => bestShift; }
            }
        }
    }
    if(pick >= 0 && iabs(bestShift) <= 5) {
        Math.pow(2.0, bestShift / 12.0) => float rate;
        for(0 => int i; i < 4; i++) smpSkank[i].samples() => smpSkank[i].pos;
        rate => smpSkank[pick].rate;
        0 => smpSkank[pick].pos;
        v * 0.25 * SMP_SKANK_K => smpSkankG.gain;
        smpSkankEnv.keyOn(); spork ~ offAfter(smpSkankEnv, 330.0);
    } else {
        48 + key => int skLo; if(key > 5) skLo - 12 => skLo;
        Std.mtof(fold(key + hSemi(chordRoot), skLo + 6, 12)) => skankSynth.freq;
        Std.mtof(fold(key + hSemi(chordRoot + 2), skLo + 6, 12)) => skankSynth2.freq;
        Std.mtof(fold(key + hSemi(chordRoot + 4), skLo + 6, 12)) => skankSynth3.freq;
        0.4 + v * 0.2 => skankSynth.pluckPos;
        0.8 => skankSynth.pluck; 0.7 => skankSynth2.pluck; 0.7 => skankSynth3.pluck;
        skankChop.keyOn();
    }
}

// ============ NOTE PLAYERS ============
fun int bassMidi(int d, int len, int strong) {
    rootIdx() => int ri;
    key + hSemi(chordRoot) => int rootAbs;
    if(d == BFIFTH) return pickOct(key + hSemi(chordRoot + 4), BASS_LO, BASS_HI, lastBassMidi);
    if(d == BOCT) {
        pickOct(rootAbs, BASS_LO, BASS_HI, lastBassMidi) => int r;
        if(r + 12 <= BASS_HI) return r + 12;
        return r;
    }
    key + mSemi(ri + d) => int m;
    // Long or strong-beat notes sit on the chord; short ones may pass
    if(len >= 2 || strong) snapToChord(m, -1, 1) => m;
    return pickOct(m, BASS_LO, BASS_HI, lastBassMidi);
}

fun void playBass(int m, int len, int s) {
    m => lastBassMidi;
    Std.mtof(m) => float bFreq;
    bFreq => bassOsc1.freq;
    bFreq * 1.002 => bassOsc2.freq; // slight detune for width
    bFreq => bassTri.freq;
    bassDriftPhase + 0.0001 => bassDriftPhase;
    bassOsc2.freq() + Math.sin(bassDriftPhase) * 0.3 => bassOsc2.freq;
    len => bassRemain;
    bassEnv.keyOn();
    // Filter follows phrase: opens in bar 3, accents on the beat
    if(phraseStep >= 32 && phraseStep < 48) 520.0 => bassFiltTarget;
    else if(s % 4 == 0) 420.0 => bassFiltTarget;
    else 340.0 => bassFiltTarget;
}

fun int leadMidi(int deg, int force, int jump) {
    rootIdx() => int ri;
    -1 => int avoid; if(lastLeadMidi >= 0) fMod(lastLeadMidi, 12) => avoid;
    snapToChord(60 + key + mSemi(ri + deg), avoid, force) => int m;
    pickOct(m, LEAD_LO, LEAD_HI, lastLeadMidi) => m;
    if(jump && m + 12 <= LEAD_HI + 2) m + 12 => m;
    return m;
}

fun void playLead(int m, float vel, int len, int thrown) {
    m => lastLeadMidi;
    Std.mtof(m) => float ldFreq;
    ldFreq => ldSin1.freq;
    ldFreq * 1.003 => ldSin2.freq; // detune pair
    ldFreq => ldTri1.freq;
    ldFreq * 0.997 => ldTri2.freq; // detune pair
    ldDriftPhase + 0.0001 => ldDriftPhase;
    ldSin2.freq() + Math.sin(ldDriftPhase) * 0.5 => ldSin2.freq;
    vel => ldDry.gain;
    len => ldRemain;
    ldEnv.keyOn();
    2800.0 + Math.random2f(0.0, 1000.0) => ldFiltTarget;
    // A light send on every note, a full throw on the marked ones
    if(thrown) 0.9 => ldToDelay.gain; else 0.12 => ldToDelay.gain;
}

// ============ MIX SHRED ============
// Everything that glides does so here, once a millisecond: filter cutoffs, send levels, master fade.
fun float tauK(float t) { return 1.0 - Math.exp(-1.0 / t); }

fun void mixShred() {
    tauK(650.0) => float kBassF;
    tauK(2100.0) => float kLdF;
    tauK(1500.0) => float kPadF;
    tauK(1200.0) => float kPadG;
    tauK(1300.0) => float kRiser;
    tauK(1500.0) => float kDly;
    tauK(2000.0) => float kMaster;
    tauK(120.0) => float kPadPitch;
    0.0 => float wowPh;
    while(true) {
        hpfCur + (hpfTarget - hpfCur) * hpfSlew => float h;
        setHPF(h);

        riserBP.freq() + (riserFreqTarget - riserBP.freq()) * kRiser => riserBP.freq;

        // Bass filter slide — slow, heavy for dub
        bassF.freq() + (bassFiltTarget - bassF.freq()) * kBassF => bassF.freq;
        if(bassFiltTarget > 300.0) bassFiltTarget * 0.99993 => bassFiltTarget;

        // Lead filter — gentle movement, organ-like
        ldF.freq() + (ldFiltTarget - ldF.freq()) * kLdF => ldF.freq;
        if(ldFiltTarget > 1500.0) ldFiltTarget * 0.99998 => ldFiltTarget;

        // Pad filter sweep with LFO — slow, dark, breathing
        0.0015 => float padLfoRate;
        if(curArr >= 3) padLfoRate * 1.4 => padLfoRate;
        if(phraseBar % 4 == 2) padLfoRate * 1.3 => padLfoRate;
        if(phraseBar >= 12) padLfoRate * 0.7 => padLfoRate;
        padLfoPhase + padLfoRate / 54.0 => padLfoPhase;
        Math.sin(padLfoPhase) * 120.0 => float padLfoMod;
        padFL.freq() + ((padFiltTarget + padLfoMod) - padFL.freq()) * kPadF => float pf;
        pf => padFL.freq; pf => padFR.freq;
        for(0 => int i; i < 3; i++) padFreqC[i] + (padFreqT[i] - padFreqC[i]) * kPadPitch => padFreqC[i];
        padFreqC[0] * 0.998 => padL1.freq; padFreqC[1] * 0.998 => padL2.freq; padFreqC[2] * 0.998 => padL3.freq;
        padFreqC[0] * 1.002 => padR1.freq; padFreqC[1] * 1.002 => padR2.freq; padFreqC[2] * 1.002 => padR3.freq;
        if(padFiltTarget > 550.0) padFiltTarget * 0.9999963 => padFiltTarget;
        padGL.gain() + (padGainTarget - padGL.gain()) * kPadG => float pg;
        pg => padGL.gain; pg => padGR.gain;

        // Delay wet level smooth — important for dub dynamics
        dlyWetL.gain() + (dlyWetTarget - dlyWetL.gain()) * kDly => float dw;
        dw => dlyWetL.gain; dw => dlyWetR.gain;

        if(impactG.gain() > 0.01) {
            impactG.gain() * 0.99944 => impactG.gain;
            impactOsc.freq() * 0.999944 => impactOsc.freq;
        } else {
            0.0 => impactG.gain;
            0.0 => impactOsc.gain;
        }

        0.125 * (1.0 - 0.6 * bassDuck) => bassG.gain;
        bassDuck * 0.9825 => bassDuck;

        orgPhase + 0.00004 => orgPhase;
        2200.0 + Math.sin(orgPhase * 60.0) * 700.0 => orgF.freq;

        // Tape wow: the echo time drifts a hair
        wowPh + 0.0000375 => wowPh;
        stepDur * 3 + Math.sin(wowPh * 40.0) * 1.2::ms => dlyL.delay;
        stepDur * 3 - Math.sin(wowPh * 40.0) * 1.2::ms => dlyR.delay;
        sirenOsc.freq() + ((250.0 + riserBP.freq() * 0.12) - sirenOsc.freq()) * 0.01 => sirenOsc.freq;

        // Throw sends decay — only the attack of a hit is thrown
        if(snrToDelay.gain() > 0.01) snrToDelay.gain() * 0.99805 => snrToDelay.gain;
        if(skankToDelay.gain() > 0.01) skankToDelay.gain() * 0.9970 => skankToDelay.gain;
        if(cowToDelay.gain() > 0.01) cowToDelay.gain() * 0.9970 => cowToDelay.gain;
        if(ldToDelay.gain() > 0.13) 0.12 + (ldToDelay.gain() - 0.12) * 0.99866 => ldToDelay.gain;

        masterGain + (masterTarget - masterGain) * kMaster => masterGain;
        masterGain * volume => float mg;
        mg * MASTER_TRIM => masterL.gain; mg * MASTER_TRIM => masterR.gain;

        1::ms => now;
    }
}

// ============ ENERGY CHANGES ============
fun void applyEnergy(int ne) {
    if(transition == 0 && energy >= 1) {
        if(ne >= 3 && energy < 3) 1 => dropFx;
        else if(ne == 0) { 4 => transition; 2 => transitionBars; }
        else if(ne < energy && energy >= 2) { 4 => transition; 1 => transitionBars; }
    }
    ne => energy;
    if(energy > 3) 3 => energy;
    if(energy < 0) 0 => energy;
    0 => havePend;
}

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
            newScale % scales.cap() => scaleType;
            newSeed % 256 => seed;
            seed % progs.cap() => progIdx;
            -1 => phraseBar; // the advance below lands it on bar 0
            0 => chordIdx;
            0 => phraseRepeat;
            for(0 => int ci; ci < 4; ci++) -1 => chordSub[ci];
            realChord(progs[progIdx][0]) => chordRoot;
            generateMotif();
        }

        if(newTs != lastEventTs && newTs > 0) {
            newTs => lastEventTs;

            0 => barsSinceEvent;
            masterTarget < 0.01 => int wasSilent;

            // Coming back from silence? Spacey dub intro
            if(wasSilent && newEnergy >= 2) {
                if((seed + newSeed) % 2 == 0) {
                    1 => introActive;
                    0 => introBar;
                    if((seed * 3 + newSeed) % 2 == 0) 2 => introLen;
                    else 4 => introLen;
                    setHPF(1000.0);
                    hpfTo(1000.0, 800.0);
                }
            }

            // Energy changes wait for the next four-bar boundary unless the music is silent
            if(wasSilent) applyEnergy(newEnergy);
            else { newEnergy => pendEnergy; 1 => havePend; }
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
    nf.write("genre dub\n");
    nf.write("bpm " + (BPM $ int) + "\n");
    nf.write("tick " + stepCount + "\n");
    nf.write("energy " + energy + "\n");
    nf.write("key " + key + "\n");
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
spork ~ mixShred();

while(true) {
    stepCount % 16 => int s;
    if(s == 1) writeNow(); // after the bar boundary settled

    // ---- BAR BOUNDARY ----
    if(s == 0) {
        readState();
        FileIO vf;
        if(vf.open(volumePath, FileIO.READ)) {
            Std.atoi(vf.readLine()) => int vol;
            vf.close();
            if(vol >= 0 && vol <= 100) vol / 100.0 => volume;
        }
        barsSinceEvent + 1 => barsSinceEvent;

        // Transition bar countdown
        if(transition > 0) {
            transitionBars - 1 => transitionBars;
            if(transitionBars <= 0) 0 => transition;
        }

        // Advance phrase / chord progression
        phraseBar + 1 => phraseBar;
        if(phraseBar >= 16) {
            0 => phraseBar;
            phraseRepeat + 1 => phraseRepeat;
            for(0 => int ci; ci < 4; ci++) -1 => chordSub[ci];
            if(phraseRepeat % 3 == 2 && energy >= 2) {
                (seed * 13 + phraseRepeat) % 4 => int subIdx;
                // Dub: up a 4th (+3 degrees of the 7-note harmony scale), kept a real triad
                realChord(progs[progIdx][subIdx] + 3) => int sub;
                if(sub != realChord(progs[progIdx][subIdx])) sub => chordSub[subIdx];
            }
            if(motifGenerated) { setArrangement(); setMutes(); }
        }
        (phraseBar / 2) % progs[progIdx].cap() => chordIdx;
        realChord(progs[progIdx][chordIdx]) => chordRoot;
        if(chordSub[chordIdx] >= 0 && phraseBar >= 8) chordSub[chordIdx] => chordRoot;

        // Energy changes land on four-bar boundaries
        if(havePend && phraseBar % 4 == 0) applyEnergy(pendEnergy);
        if(phraseBar == 0 && formPos == 3 && energy >= 2 && motifGenerated) 1 => dropFx;

        // Energy decay
        if(barsSinceEvent > 6 && energy > 0 && transition == 0 && phraseBar % 4 == 0) {
            energy - 1 => energy;
            0 => barsSinceEvent;
        }

        // Fade out when idle — no auto-evolution, just graceful silence
        if(barsSinceEvent > 10 && energy == 0 && transition == 0) {
            0.0 => masterTarget;
        }

        // Drum fill at phrase boundaries
        0 => drumFill;
        if(energy >= 1 && motifGenerated) {
            if(phraseBar == 15) 2 => drumFill;
            else if(phraseBar % 4 == 3) 1 => drumFill;
        }

        // ---- INTRO: call to the dancefloor ----
        if(introActive) {
            introBar + 1 => introBar;
            if(introBar > introLen) {
                // DROP — one-drop groove lands
                0 => introActive;
                hpfTo(20.0, 30.0);
                setRvMix(RV_MIX_BASE);
                setRvFb(RV_FB_BASE);
                DLY_WET_BASE => dlyWetTarget;
                setDlyFb(DLY_FB_BASE);
            } else {
                introBar $ float / introLen $ float => float p;
                // HPF sweeps down: reveal the sub bass gradually
                hpfTo(1000.0 * (1.0 - p) * (1.0 - p) + 20.0, 800.0);
                // Reverb + delay wash: classic dub intro — echoes building
                setRvMix(RV_MIX_BASE * 1.35);
                setRvFb(RV_FB_BASE);
                DLY_WET_BASE * 1.4 => dlyWetTarget;
                setDlyFb(0.62);
            }
        }

        // ---- FX: occasional tension/release ----
        if(fxType == 0 && energy >= 2 && motifGenerated && phraseBar == 12 && transition == 0 && !introActive) {
            (seed * 7 + stepCount / 320) % 5 => int fxRoll;
            if(fxRoll < 2) {
                1 + (seed / 7 + stepCount / 320) % 3 => fxType;
                0 => fxBar;
                4 => fxLen;
            }
        }
        if(fxType > 0) {
            fxBar + 1 => fxBar;
            if(fxBar > fxLen) {
                0 => fxType; 0 => fxBar;
                hpfTo(20.0, 400.0);
            } else {
                fxBar $ float / fxLen $ float => float p;
                if(fxType == 1) {
                    // HPF sweep: subtle for dub — don't thin the sub too much
                    hpfTo(20.0 + p * p * 600.0, 700.0);
                } else if(fxType == 2) {
                    // Reverb wash: boost dub splash
                    setRvMix(RV_MIX_BASE + p * 0.18);
                    setRvFb(RV_FB_BASE + p * 0.10);
                } else if(fxType == 3) {
                    // Delay throw swell: crank the dub delay wet + feedback
                    DLY_WET_BASE + p * 0.20 => dlyWetTarget;
                    DLY_FB_BASE + p * 0.34 => float dfb;
                    setDlyFb(dfb);
                }
            }
        }
        if(fxType == 0 && !introActive) {
            if(rvMixL.gain() > RV_MIX_BASE + 0.01) setRvMix(rvMixL.gain() * 0.95 + RV_MIX_BASE * 0.05);
            if(rvFb1.gain() > RV_FB_BASE + 0.01) setRvFb(rvFb1.gain() * 0.95 + RV_FB_BASE * 0.05);
            if(dlyFbL.gain() > DLY_FB_BASE + 0.01) setDlyFb(dlyFbL.gain() * 0.95 + DLY_FB_BASE * 0.05);
            if(transition != 4 && dlyWetTarget > DLY_WET_BASE + 0.005) dlyWetTarget * 0.9 + DLY_WET_BASE * 0.1 => dlyWetTarget;
        }
    }

    // ---- TRANSITION FX ----
    0 => int kickMuted;
    0 => int hatFill;
    // Mixing-desk mute for this bar (1 = drums out, 2 = bass out)
    0 => int muteNow;
    if(motifGenerated && energy >= 2 && transition == 0 && !introActive && phraseBar >= 0) dubMute[phraseBar] => muteNow;
    if(muteNow == 1) 1 => kickMuted;

    // Drum level from the form: 0 out, 1 tops, 2 one-drop, 3 full
    3 => int dl;
    if(motifGenerated && energy >= 2 && !introActive && transition == 0) drumLv[phraseBar] => dl;
    if(dl < 2) 1 => kickMuted;
    energy => int kRow;
    if(dl == 2 && kRow > 2) 2 => kRow;

    0 => building;
    if(motifGenerated && energy >= 2 && formPos == 2 && phraseBar >= 12) 1 => building;
    if(building) {
        ((phraseBar - 12) * 16 + s) / 64.0 => float bp;
        0.03 + 0.07 * bp => riserG.gain;
        500.0 + 8000.0 * bp * bp => riserFreqTarget;
        if(phraseBar == 15 && s >= 8) 1 => hatFill;
    } else {
        if(riserG.gain() > 0.0) 0.0 => riserG.gain;
        500.0 => riserFreqTarget;
    }

    if(dropFx && s == 0) {
        0 => dropFx;
        0.5 => impactG.gain;
        45.0 => impactOsc.freq;
        0.9 => impactOsc.gain;
        hitRim(1.0, 0.6);
        hitKick(1.0);
    } else if(transition == 4) {
        // BREAKDOWN: let delay tails ring, filter everything down
        1 => kickMuted;
        80.0 => bassFiltTarget;
        800.0 => ldFiltTarget;
        0.0 => padGainTarget;
        DLY_WET_BASE * 1.4 => dlyWetTarget;
    }

    // ---- KICK (one-drop, humanised) ----
    if(!kickMuted && kPat[kRow][s]) {
        hitKick(0.5 + 0.5 * (kickVel[s] + jitter(seed * 7919 + stepCount * 31 + 1)));
    }

    // ---- HATS (off-beat, shuffled) ----
    if(hatFill) {
        (s $ float) / 16.0 => float fillVel;
        hitHat(fillVel);
        if(s % 4 == 0) hitOpen(0.6);
    } else {
        if(muteNow != 1 && dl >= 1 && chPat[energy][s]) hitHat(hatVel[s] + jitter(seed * 7919 + stepCount * 31 + 2));
        if(muteNow != 1 && dl >= 1 && ohPat[energy][s]) hitOpen(hatVel[s] + jitter(seed * 7919 + stepCount * 31 + 3));
    }

    // ---- RIM (one-drop, with delay throws) ----
    if(muteNow != 1 && dl >= 1 && snrPat[energy][s]) {
        // Throw the rim into the delay at chord ends and into desk mutes — not every hit
        0 => int nextMute;
        if(motifGenerated && energy >= 2) dubMute[(phraseBar + 1) % 16] => nextMute;
        0.0 => float thr;
        if(phraseBar % 4 == 3 || nextMute > 0 || muteNow == 2 || formPos == 4 || dl == 1) 0.9 => thr;
        hitRim(snrVel[s], thr);
    }

    // ---- DRUM MICRO-VARIATION ----
    if(energy >= 2 && muteNow != 1 && dl >= 3) {
        (seed + phraseBar * 7) % 8 => int drumVar;
        // Extra ghost hat on empty step
        if(drumVar < 3 && s == 9 && !chPat[energy][s]) hitHat(0.05);
        // Extra open hat ghost
        if(drumVar >= 6 && s == 5 && !ohPat[energy][s]) hitOpen(0.05);
    }

    // ---- DRUM FILL (rimshot rolls into delay at phrase boundaries) ----
    if(energy >= 3 && muteNow != 1 && dl >= 3 && !hatFill) {
        if(s % 2 == 1) hitShaker(0.5 + jitter(seed * 7919 + stepCount * 31 + 6) * 4.0);
        if(s == 6 || s == 14) hitTamb(0.5);
    }
    if(energy >= 2 && muteNow != 1 && dl >= 1 && s == 12 && phraseBar % 4 == 3 && (seed + phraseRepeat) % 3 == 0) hitCrash(0.9);
    if(energy >= 2 && muteNow != 1 && dl >= 1 && s == 10 && (phraseBar % 4 == 3 || formPos == 4 && phraseBar % 2 == 1)) hitCowbell(0.8, 0.8);

    if(drumFill > 0 && energy >= 1 && muteNow != 1 && dl >= 1) {
        if(drumFill == 2) {
            // Big fill (end of 16-bar phrase): rim roll into delay — echoes become the fill
            if(s >= 6 && s % 2 == 0 && !snrPat[energy][s]) hitRim(0.375 + 0.625 * (s $ float) / 16.0, 0.5);
            if(s == 10 || s == 14) hitOpen(0.7);
        } else {
            // Small fill (end of 4-bar chord): rim tap on step 14, thrown into delay
            if(s == 14 && !snrPat[energy][s]) hitRim(0.5, 0.4);
        }
    }

    // ---- ARRANGEMENT: determine what plays this bar ----
    0 => int arrLevel;
    if(motifGenerated) arrangement[phraseBar] => arrLevel;
    if(energy < 2) { if(arrLevel > 1) 1 => arrLevel; }
    arrLevel => curArr;

    // ---- SKANK GUITAR (beats 2 & 4, chord chop, comes and goes with the arrangement) ----
    if(transition != 4 && energy >= 2 && arrLevel >= 2 && skankPat[energy][s]) {
        hitSkank(0.85 + jitter(seed * 7919 + stepCount * 31 + 5));
        // Last skank of each chord goes into the echo
        if(s == 14 && (phraseBar % 4 == 3 || formPos == 4)) 0.8 => skankToDelay.gain; else 0.0 => skankToDelay.gain;
    }

    // ---- ORGAN BUBBLE ----
    if(transition != 4 && energy >= 2 && arrLevel >= 2 && dl >= 1 && muteNow != 1) {
        0 => int og;
        if(energy >= 3) orgPatHi[s] => og; else orgPatLo[s] => og;
        if(og) hitOrgan(s, 0.8 + jitter(seed * 7919 + stepCount * 31 + 7) * 2.0);
    }

    // ---- SUB BASS (the riddim: cell-derived, gated notes, desk mute 2 drops it out) ----
    0 => int bassOn;
    if(transition != 4 && arrLevel >= 1 && motifGenerated && muteNow != 2) 1 => bassOn;
    if(phraseBar % 4 == 3 && s >= 8 && (seed + phraseRepeat) % 2 == 0) 0 => bassOn;
    if(bassRemain > 0) {
        bassRemain - 1 => bassRemain;
        if(bassRemain == 0) bassEnv.keyOff();
    }
    if(!bassOn) {
        if(bassRemain > 0) { 0 => bassRemain; bassEnv.keyOff(); }
    } else {
        bassLine[phraseStep % PHRASE_LEN] => int bDeg;
        if(bDeg != REST) {
            bassLen[phraseStep % PHRASE_LEN] => int bLen;
            if(bLen < 1) 1 => bLen;
            playBass(bassMidi(bDeg, bLen, s % 8 == 0), bLen, s);
        }
    }

    // ---- PAD (dark minor triad, follows arrangement + phrase dynamics) ----
    if(transition != 4 && s == 0 && arrLevel >= 2) {
        // Close voicing between E3 and E4: smooth voice leading, clear of the sub
        Std.mtof(fold(key + hSemi(chordRoot), 52, 12)) => float pf1;
        Std.mtof(fold(key + hSemi(chordRoot + 2), 52, 12)) => float pf2;
        Std.mtof(fold(key + hSemi(chordRoot + 4), 52, 12)) => float pf3;
        pf1 => padFreqT[0]; pf2 => padFreqT[1]; pf3 => padFreqT[2];
        if(padFreqC[0] < 1.0) { pf1 => padFreqC[0]; pf2 => padFreqC[1]; pf3 => padFreqC[2]; }
        // Pad dynamics follow phrase position
        phraseBar % 4 => int barInArc;
        phraseBar % 2 => int barInChord;
        if(barInArc < 2) 0.05 => padGainTarget;
        else if(barInArc == 2) 0.09 => padGainTarget;
        else 0.035 => padGainTarget;
        if(energy >= 3) padGainTarget * 1.3 => padGainTarget;
        // Dark filter — opens through the chord
        550.0 + barInChord * 200.0 + (barInArc / 2) * 120.0 => padFiltTarget;
    } else if(arrLevel < 2) {
        0.0 => padGainTarget;
    }

    // ---- MELODICA/ORGAN LEAD (cell motif, selective delay throws) ----
    if(ldRemain > 0) {
        ldRemain - 1 => ldRemain;
        if(ldRemain == 0) ldEnv.keyOff();
    }
    if(transition != 4 && motifGenerated && arrLevel >= 3) {
        motif[phraseStep % PHRASE_LEN] => int deg;
        phraseBar / 4 => int motifRep;
        // Rep 1 drops one note (never the cell in bar 1, never the resolution)
        if(motifRep == 1 && deg != REST && dropN > 0 && phraseStep == dropCand[(seed + phraseRepeat * 3) % dropN]) REST => deg;
        phraseStep % 16 => int localStep;
        if(deg != REST) {
            // Strong beats and thrown (held) notes are chord tones; quick notes may pass
            0 => int force;
            if(localStep % 8 == 0 || delayThrow[phraseStep % PHRASE_LEN]) 1 => force;
            // Rep 2 lifts the bar 3 peak an octave
            0 => int jump;
            if(motifRep == 2 && phraseStep == peakStep) 1 => jump;
            leadMidi(deg, force, jump) => int lMidi;
            // Velocity: sparse, bar 3 peaks, bar 4 pulls back
            0.07 => float ldVel;
            if(localStep % 4 == 0) 0.11 => ldVel;
            else if(localStep % 2 == 0) 0.09 => ldVel;
            if(phraseStep >= 32 && phraseStep < 48) ldVel * 1.15 => ldVel;
            if(phraseStep >= 48) ldVel * 0.6 => ldVel;
            2 => int nLen;
            if(delayThrow[phraseStep % PHRASE_LEN]) 3 => nLen;
            playLead(lMidi, ldVel, nLen, delayThrow[phraseStep % PHRASE_LEN]);
        } else if(motifRep == 3 && phraseStep + 1 < PHRASE_LEN && motif[phraseStep + 1] != REST
                  && (seed + phraseStep + phraseRepeat * 5) % 3 == 0) {
            // Rep 3 adds an approach note from below, a step or tone under the target
            phraseStep + 1 => int tStep;
            0 => int tForce;
            if((tStep % 16) % 8 == 0 || delayThrow[tStep]) 1 => tForce;
            leadMidi(motif[tStep], tForce, 0) => int tMidi;
            tMidi - 1 => int aMidi;
            if(!inScale(aMidi)) tMidi - 2 => aMidi;
            if(aMidi < LEAD_LO) aMidi + 12 => aMidi;
            playLead(aMidi, 0.07, 1, 0);
        }
    } else {
        if(ldRemain > 0) { 0 => ldRemain; ldEnv.keyOff(); }
    }

    if(motifGenerated) {
        phraseStep + 1 => phraseStep;
        if(phraseStep >= PHRASE_LEN) 0 => phraseStep;
    }

    // Swing: even steps long, odd steps take the remainder
    if(s % 2 == 0) stepDur * 2.0 * swingAmt => now;
    else stepDur * 2.0 * (1.0 - swingAmt) => now;

    stepCount + 1 => stepCount;
}
