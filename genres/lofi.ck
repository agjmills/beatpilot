// lofi.ck - Beatpilot Lo-fi / Chillhop Engine
// 85 BPM, mellow, jazzy, dusty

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
// Samples are optional — install with ./install-samples.sh
// Falls back to synthesis when samples/ doesn't exist
me.dir() + "/../samples/lofi/" => string smpDir;
0 => int useSamples;

// ============ CLOCK ============
85.0 => float BPM;
(60.0 / BPM / 4.0)::second => dur stepDur;
0.63 => float swingAmt; // heavy swing — lofi lives on shuffle
22::ms => dur snareLag;  // backbeat sits lazily behind the grid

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
0.8 => float volCur;
0 => int drumFill;
0 => int arrLevel;
0 => int formPass;       // phraseRepeat % 4: A, A', B, A''
0 => int keyShift;       // B section sits a fourth up
0 => int chordMod;       // 0 diatonic, 1 dominant 7th, 2 minor iv
0 => int chordId;
0 => int pendingEnergy;
0 => int energyPending;
0 => int drumLvl;        // 0 out, 1 tops, 2 half-time, 3 full
1.0 => float duck;
1.0 => float wowMul;

// ============ FX STATE (occasional tension/release) ============
// 0=none, 1=hpf_sweep, 2=reverb_wash, 3=delay_swell
0 => int fxType;
0 => int fxBar;
0 => int fxLen;

// ============ INTRO STATE (call to the dancefloor) ============
0 => int introActive;
0 => int introBar;
0 => int introLen;
800.0 => float introHpf;

// ============ SCALES (7-note modes, so stacked thirds give real chords) ============
// major, dorian, natural minor, lydian
[[0,2,4,5,7,9,11], [0,2,3,5,7,9,10], [0,2,3,5,7,8,10], [0,2,4,6,7,9,11]] @=> int scales[][];

// ============ PHRASE / CHORD PROGRESSION ============
// Scale-degree roots; each becomes a 7th/9th chord in the current mode.
[[1, 4, 0, 5],   // ii-V-I-vi
 [0, 5, 1, 4],   // I-vi-ii-V turnaround
 [3, 2, 1, 0],   // IV-iii-ii-I descending
 [5, 3, 0, 4],   // vi-IV-I-V (darker)
 [3, 4, 2, 5],   // IV-V-iii-vi "royal road"
 [0, 3, 2, 5]] @=> int progs[][]; // I-IV-iii-vi
0 => int progIdx;
0 => int chordIdx;
0 => int chordRoot;
0 => int phraseBar;
0 => int phraseRepeat;  // how many times the 16-bar phrase has cycled
int chordSub[4];        // chord substitution slots (-1 = no sub)
int chordPc[4];         // pitch classes of root, 3rd, 5th, 7th of the current chord
int chordTone[5];       // the same plus the 9th
int voicing[4];         // keys voicing currently sounding (MIDI)
int nextVoicing[4];
0 => int pushed;        // keys anticipated this bar's chord at the end of the last bar
-1 => int keysChord;    // chordId the keys voicing was built for
60 => int leadAnchor;   // MIDI of the chord root in the lead register (voice-led)

// ============ LEAD MOTIF (4-bar phrase — sparse, melodic) ============
-99 => int REST;
-98 => int WALK;       // bass: chromatic-ish approach into the next chord root
64 => int PHRASE_LEN;
int motif[64];          // lead: degrees relative to the chord root (REST = rest)
int bassLine[64];       // bass: degrees relative to the chord root (REST = rest)
0 => int motifGenerated;
0 => int phraseStep;    // current position in the 64-step phrase (shared by bass + lead)
0 => int compType;      // keys comping rhythm
32 => int peakStep;     // bar-3 peak note, octave-jumped on the third repetition

// Arrangement mask: which bars (0-15) have which layers active
// 0=nothing, 1=bass + sparse keys, 2=bass + comping keys, 3=+ lead
int arrangement[16];

fun int note(int degree, int octave) {
    scales[scaleType] @=> int scl[];
    scl.cap() => int n;
    degree => int d;
    octave => int o;
    while(d < 0) { d + n => d; o - 1 => o; }
    return key + keyShift + o * 12 + scl[d % n] + (d / n) * 12;
}

fun int pcOf(int m) { return ((m % 12) + 12) % 12; }

fun float jitter(int n) {
    (n * 1103515245 + 12345) & 0x7fffffff => int h;
    return ((h >> 8) % 1001 - 500) / 10000.0;
}

fun int isDim(int r) {
    note(r + 4, 0) - note(r, 0) => int fifth;
    return fifth != 7;
}

// A degree whose triad would be diminished swaps for the chord a third below.
fun int fixRoot(int r) {
    ((r % 7) + 7) % 7 => r;
    if(isDim(r)) (r + 5) % 7 => r;
    return r;
}

// Two bars per chord; bars 14-15 are the turnaround into the next pass.
fun int slotMod(int bar) {
    if(bar == 14 && (formPass == 1 || formPass == 3)) return 1;
    if(formPass == 2 && (bar == 10 || bar == 11) && !isDim(3)) return 2;
    return 0;
}

fun int chordAt(int bar) {
    slotMod(bar) => int m;
    if(m == 2) return 3;
    0 => int r;
    if(bar == 14) 1 => r;
    else if(bar == 15) 4 => r;
    else {
        (bar / 2) % 4 => int i;
        progs[progIdx][i] => r;
        if(chordSub[i] >= 0) chordSub[i] => r;
    }
    if(m == 1) return ((r % 7) + 7) % 7;
    return fixRoot(r);
}

fun void tonesFor(int root, int mod, int t[]) {
    pcOf(note(root, 0)) => t[0];
    pcOf(note(root + 2, 0)) => t[1];
    pcOf(note(root + 4, 0)) => t[2];
    pcOf(note(root + 6, 0)) => t[3];
    pcOf(note(root + 8, 0)) => t[4];
    if(mod == 1) {
        pcOf(t[0] + 4) => t[1]; pcOf(t[0] + 7) => t[2];
        pcOf(t[0] + 10) => t[3]; pcOf(t[0] + 2) => t[4];
    } else if(mod == 2) {
        if(pcOf(t[1] - t[0]) == 4) pcOf(t[0] + 3) => t[1];
        if(pcOf(t[3] - t[0]) == 11) pcOf(t[0] + 10) => t[3];
    }
}

fun void setChordPcs(int root) {
    tonesFor(root, chordMod, chordTone);
    for(0 => int i; i < 4; i++) chordTone[i] => chordPc[i];
}

// Rootless voicing (3rd, 5th, 7th, 9th — the bass has the root), choosing the
// inversion that moves the fewest semitones from the previous chord.
fun void buildVoicing(int root, int mod, int prev[], int out[]) {
    int tn[5];
    tonesFor(root, mod, tn);
    int pc[4];
    tn[1] => pc[0]; tn[2] => pc[1]; tn[3] => pc[2]; tn[4] => pc[3];
    tn[0] => int rp;
    if(pcOf(pc[3] - rp) == 1) rp => pc[3]; // b9 would grind: double the root instead
    999999 => int best;
    int cand[4];
    for(0 => int r; r < 4; r++) {
        for(0 => int lo; lo < 2; lo++) {
            // lowest note in E3..D#4 (lo=0) or one octave lower window start
            52 + lo * 6 => int floorM;
            floorM + pcOf(pc[r] - floorM) => cand[0];
            for(1 => int i; i < 4; i++) {
                pc[(r + i) % 4] => int p;
                cand[i - 1] + 1 + pcOf(p - (cand[i - 1] + 1)) => cand[i];
            }
            if(cand[3] > 77) continue;
            0 => int cost;
            if(prev[0] > 0) {
                for(0 => int i; i < 4; i++) Std.abs(cand[i] - prev[i]) +=> cost;
            } else {
                Std.abs(cand[0] + cand[3] - 124) => cost;
            }
            // close semitone rubs between neighbouring voices sound muddy on Rhodes
            for(1 => int i; i < 4; i++) if(cand[i] - cand[i - 1] == 1) 8 +=> cost;
            if(cost < best) {
                cost => best;
                for(0 => int i; i < 4; i++) cand[i] => out[i];
            }
        }
    }
}

fun int isChordTone(int m) {
    for(0 => int i; i < 4; i++) if(pcOf(m) == chordPc[i]) return 1;
    return 0;
}

// Notes a semitone above a chord tone (the 11th over a major chord, b9s, b6
// over minor) are resolved down onto that chord tone.
fun int fixAvoid(int m) {
    if(isChordTone(m)) return m;
    for(0 => int i; i < 4; i++) {
        if(pcOf(m - chordPc[i]) == 1) return m - 1;
    }
    return m;
}

fun int rubsVoicing(int m) {
    for(0 => int i; i < 4; i++) {
        pcOf(m - voicing[i]) => int d;
        if(d == 1 || d == 11) return 1;
    }
    return 0;
}

// On the beat the melody lands on a chord tone (or the 9th, a lofi colour)
fun int snapStrong(int m) {
    if(isChordTone(m) || pcOf(m - chordPc[0]) == 2) return m;
    if(isChordTone(m - 1)) return m - 1;
    if(isChordTone(m + 1)) return m + 1;
    if(isChordTone(m - 2)) return m - 2;
    return m + 2;
}

// A held note must be a chord tone that does not rub a semitone against the keys.
fun int settle(int m) {
    if(isChordTone(m) && !rubsVoicing(m)) return m;
    [-1, 1, -2, 2, -3, 3] @=> int offs[];
    for(0 => int i; i < offs.cap(); i++) {
        m + offs[i] => int c;
        if(isChordTone(c) && !rubsVoicing(c)) return c;
    }
    return m;
}

int drumArr[16];

fun void setArrangement() {
    int a[];
    int d[];
    if(formPass == 0) {
        // Statement: one of three plans, rotating each cycle
        (seed + phraseRepeat / 4) % 3 => int t;
        if(t == 0) [1,1,1,1, 2,2,2,2, 3,3,3,3, 2,2,2,2] @=> a;
        else if(t == 1) [1,1,1,1, 3,3,3,3, 2,2,2,2, 3,3,3,3] @=> a;
        else [3,3,3,3, 3,3,3,3, 2,2,2,2, 1,1,2,2] @=> a;
        [2,3,3,3, 3,3,3,3, 3,3,3,3, 3,3,3,3] @=> d;
    } else if(formPass == 1) {
        // Development: Rhodes and vibraphone trade the cell, kick drops out before the break
        [2,2,2,2, 3,3,3,3, 2,2,2,2, 3,3,3,3] @=> a;
        [3,3,3,3, 3,3,3,3, 3,3,3,3, 3,3,1,2] @=> d;
    } else if(formPass == 2) {
        // B section: breakdown, tops and half-time, the lead returns in the last block
        [1,1,1,1, 2,2,2,2, 2,2,2,2, 3,3,3,3] @=> a;
        [1,1,1,1, 2,2,2,2, 2,2,2,2, 2,2,2,2] @=> d;
    } else {
        // Return, then stripped back to bass for the outro
        [3,3,3,3, 3,3,3,3, 2,2,2,2, 1,1,1,1] @=> a;
        [3,3,3,3, 3,3,3,3, 3,3,3,3, 2,2,1,1] @=> d;
    }
    for(0 => int i; i < 16; i++) { a[i] => arrangement[i]; d[i] => drumArr[i]; }
}

fun void generateMotif() {
    seed => int s;
    for(0 => int i; i < PHRASE_LEN; i++) { REST => motif[i]; REST => bassLine[i]; }

    // --- CELL-BASED COMPOSITION ---
    // A short 3-note cell, then repeated/transposed/varied. Degrees are relative
    // to the chord root, so the phrase moves with the harmony.
    int cellDeg[3];
    int cellPos[3];

    [0, 2, 4, 2, 0] @=> int starts[];         // start on root, 3rd or 5th
    starts[(s / 7) % starts.cap()] => cellDeg[0];
    [1, 2, -1, 2, 1, -2] @=> int leaps[];
    leaps[(s / 11) % leaps.cap()] => int leap1;
    cellDeg[0] + leap1 => cellDeg[1];
    [-1, 0, 1, -1, 0] @=> int resolves[];
    resolves[(s / 2) % resolves.cap()] => int res;
    if(leap1 + res == 0) 0 => res; // a neighbour wobble is its own retrograde
    cellDeg[1] + res => cellDeg[2];

    // Cell rhythm: wide and lazy (odd steps land on the swung 16th)
    [[0, 4, 6], [0, 3, 6], [0, 4, 8], [2, 4, 7], [0, 6, 8]] @=> int cellRhythms[][];
    cellRhythms[(s / 3) % cellRhythms.cap()] @=> int cR[];
    cR[0] => cellPos[0]; cR[1] => cellPos[1]; cR[2] => cellPos[2];

    (s / 5) % 3 => int varType; // 0=transpose up, 1=invert, 2=retrograde

    // --- Bar 1: the cell ---
    for(0 => int i; i < 3; i++) cellDeg[i] => motif[cellPos[i]];

    // --- Bar 2: the cell varied ---
    if(varType == 0) {
        for(0 => int i; i < 3; i++) cellDeg[i] + 2 => motif[16 + cellPos[i]];
    } else if(varType == 1) {
        cellDeg[0] => motif[16 + cellPos[0]];
        cellDeg[0] - leap1 => motif[16 + cellPos[1]];
        cellDeg[0] - leap1 - res => motif[16 + cellPos[2]];
    } else {
        for(0 => int i; i < 3; i++) cellDeg[2 - i] + 1 => motif[16 + cellPos[i]];
    }

    // --- Bar 3: the cell twice, first higher, then original with approach ---
    for(0 => int i; i < 3; i++) {
        cellPos[i] => int p;
        if(p > 7) 7 => p;
        cellDeg[i] + 2 => motif[32 + p];
    }
    cellDeg[0] - 1 => motif[32 + 9];       // approach note from below
    cellDeg[0] => motif[32 + 10];
    cellDeg[1] => motif[32 + 12];

    // --- Bar 4: half the cell, then resolve to the root and breathe ---
    cellDeg[1] => motif[48];
    cellDeg[0] + 1 => motif[51];
    0 => int home;
    if(cellDeg[0] >= 4) 7 => home;          // nearest root (octave above for high cells)
    home => motif[56];

    32 => peakStep;
    for(32 => int i; i < 48; i++) {
        if(motif[i] != REST && (motif[peakStep] == REST || motif[i] > motif[peakStep])) i => peakStep;
    }

    // --- BASS LINE: same cell intervals, locked to the kick (steps 0 and 10) ---
    0 => bassLine[0];  leap1 => bassLine[10];
    0 => bassLine[16];
    if(varType == 0) leap1 + 2 => bassLine[26];
    else if(varType == 1) 0 - leap1 => bassLine[26];
    else res + leap1 => bassLine[26];
    // Bar 3: busier, mirrors the lead's development
    0 => bassLine[32]; leap1 => bassLine[38]; leap1 + res => bassLine[42]; -1 => bassLine[46];
    // Bar 4: roots, resolving
    0 => bassLine[48]; 0 => bassLine[58]; WALK => bassLine[62];

    (s / 17) % 3 => compType;
    setArrangement();

    0 => phraseStep;
    1 => motifGenerated;
}

// ============ MASTER BUS (stereo, limited) ============
class Sat extends Chugen {
    fun float tick(float x) { return x / (1.0 + 0.6 * Std.fabs(x)); }
}
Gain masterL => LPF tapeL => Sat satL => HPF hpfL => Dyno limL => dac.left;
Gain masterR => LPF tapeR => Sat satR => HPF hpfR => Dyno limR => dac.right;
7000.0 => tapeL.freq; 7000.0 => tapeR.freq;
0.6 => tapeL.Q; 0.6 => tapeR.Q;
0.7 => hpfL.Q; 0.7 => hpfR.Q;
20.0 => hpfL.freq; 20.0 => hpfR.freq;
limL.limit(); limR.limit();
0.7 => limL.thresh; 0.7 => limR.thresh;
5::ms => limL.attackTime; 5::ms => limR.attackTime;
100::ms => limL.releaseTime; 100::ms => limR.releaseTime;
0.0 => masterL.gain; 0.0 => masterR.gain;
20.0 => float hpfCur;
20.0 => float hpfTarget;

fun void setHPF(float f) {
    f => hpfCur; f => hpfTarget;
    f => hpfL.freq; f => hpfR.freq;
}

Gain dryL => masterL;
Gain dryR => masterR;
0.78 => dryL.gain; 0.78 => dryR.gain;

// ============ REVERB ============
// Send bus: keys, lead and snare only; the wet is tapped outside the loop,
// alternating left and right.
Gain rvIn => HPF rvSend;
220.0 => rvSend.freq;
rvSend => DelayL rv1 => Gain rvFb1 => LPF rvF1;
rvSend => DelayL rv2 => Gain rvFb2 => LPF rvF2;
rvSend => DelayL rv3 => Gain rvFb3 => LPF rvF3;
rvSend => DelayL rv4 => Gain rvFb4 => LPF rvF4;
rvF1 => rv3; rvF2 => rv4; rvF3 => rv1; rvF4 => rv2;
Gain rvWetL => masterL;
Gain rvWetR => masterR;
rvF1 => rvWetL; rvF2 => rvWetR; rvF3 => rvWetL; rvF4 => rvWetR;
0.18::second => rv1.max; 0.1573::second => rv1.delay;
0.25::second => rv2.max; 0.2137::second => rv2.delay;
0.32::second => rv3.max; 0.2891::second => rv3.delay;
0.42::second => rv4.max; 0.3719::second => rv4.delay;
[0.42, 0.40, 0.38, 0.36] @=> float rvFbBase[];
0.42 => rvFb1.gain; 0.40 => rvFb2.gain; 0.38 => rvFb3.gain; 0.36 => rvFb4.gain;
2000.0 => rvF1.freq; 1800.0 => rvF2.freq; 1500.0 => rvF3.freq; 1300.0 => rvF4.freq;
0.22 => float rvMixBase;
rvMixBase => rvWetL.gain; rvMixBase => rvWetR.gain;
0.0 => float rvBoost;
0.0 => float rvBoostT;

// ============ SAMPLE BUFFERS (optional — loaded if samples/ exists) ============
Gain kickBus => Pan2 kickPan;
Gain snBus => Pan2 snarePan;
Gain hatBus => Pan2 hatPan;
kickPan.left => dryL; kickPan.right => dryR;
snarePan.left => dryL; snarePan.right => dryR;
hatPan.left => dryL; hatPan.right => dryR;
0.3 => hatPan.pan;
snBus => Gain snRv => rvIn;
0.8 => snRv.gain;

SndBuf smpKick => Gain smpKickG => kickBus;
SndBuf smpSnare => Gain smpSnareG => snBus;
SndBuf smpSnareGhost => Gain smpSnareGhostG => snBus;
SndBuf smpHat => Gain smpHatG => hatBus;
SndBuf smpHatOpen => Gain smpHatOpenG => hatBus;
SndBuf smpRide => Gain smpRideG => hatBus;
0.0 => smpRideG.gain;
0.0 => smpKickG.gain; 0.0 => smpSnareG.gain; 0.0 => smpSnareGhostG.gain;
0.0 => smpHatG.gain; 0.0 => smpHatOpenG.gain;

// Each sample matches its synth counterpart's level within ~2 dB.
10.0 => float smpKickLvl;
2.0 => float smpSnareLvl;
8.0 => float smpGhostLvl;
2.6 => float smpHatLvl;
2.6 => float smpOpenLvl;
3.2 => float smpRideLvl;
0.35 => float synthKickMix; // synth sub under the kick sample

FileIO smpTest;
if(smpTest.open(smpDir + "kick.wav", FileIO.READ)) {
    smpTest.close();
    smpKick.read(smpDir + "kick.wav");
    smpSnare.read(smpDir + "snare.wav");
    smpSnareGhost.read(smpDir + "snare_ghost.wav");
    smpHat.read(smpDir + "hat_closed.wav");
    smpHatOpen.read(smpDir + "hat_open.wav");
    smpRide.read(smpDir + "ride.wav");
    smpRide.samples() => smpRide.pos;
    smpKick.samples() => smpKick.pos;
    smpSnare.samples() => smpSnare.pos;
    smpSnareGhost.samples() => smpSnareGhost.pos;
    smpHat.samples() => smpHat.pos;
    smpHatOpen.samples() => smpHatOpen.pos;
    1 => useSamples;
    <<< "Beatpilot [lofi]: samples loaded" >>>;
} else {
    <<< "Beatpilot [lofi]: no samples found, using synthesis" >>>;
}

// ============ VELOCITY MAPS ============
[1.0, 0.0, 0.5, 0.0, 0.9, 0.0, 0.4, 0.6, 0.95, 0.0, 0.8, 0.0, 0.85, 0.0, 0.55, 0.3] @=> float kickVel[];
[0.7, 0.25, 0.5, 0.25, 0.8, 0.25, 0.5, 0.3, 0.7, 0.25, 0.5, 0.25, 0.8, 0.3, 0.5, 0.35] @=> float hatVel[];

// ============ KICK (soft, round — sample-accurate envelope in its own shred) ============
SinOsc kickOsc => LPF kickLPF => Gain kickG => kickBus;
0.0 => kickOsc.gain;
300.0 => kickLPF.freq;
0.5 => kickG.gain;
0 => int kickId;

fun void kickShred(float amp, int id) {
    0.0 => kickOsc.phase;
    for(0 => int i; i < 280; i++) {
        if(id != kickId) return; // a newer kick took over
        i / 1000.0 => float t;
        52.0 + 110.0 * Math.exp(-t * 55.0) => kickOsc.freq;
        amp * Math.exp(-t * 14.0) => kickOsc.gain;
        1::ms => now;
    }
    if(id == kickId) 0.0 => kickOsc.gain;
}

// Two-bar patterns: [energy][bar parity * 16 + step]. Boom-bap at 2, sparser at 1, busier at 3.
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 1,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0],
 [1,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0, 1,0,0,0,0,0,0,0,0,0,1,0,0,0,0,1],
 [1,0,0,0,0,0,0,1,0,0,1,0,0,0,0,0, 1,0,0,0,0,0,0,1,0,0,1,0,0,0,1,0]] @=> int kPat[][];

0 => int kickSmpId;
fun void kickSmpShred(float lvl, int id) {
    for(0 => int i; i < 400; i++) {
        if(id != kickSmpId) return;
        1.0 => float e;
        if(i > 80) Math.exp(-(i - 80) / 1000.0 * 8.0) => e;
        lvl * e => smpKickG.gain;
        1::ms => now;
    }
    0.0 => smpKickG.gain;
}

fun void kickHit(float vel) {
    if(useSamples) {
        0 => smpKick.pos;
        kickSmpId + 1 => kickSmpId;
        spork ~ kickSmpShred(smpKickLvl * (0.6 + 0.4 * vel), kickSmpId);
    }
    1.0 - 0.45 * vel => float d;
    if(d < duck) d => duck;
    0.4 + 0.2 * vel => float kAmp;
    if(useSamples) synthKickMix *=> kAmp;
    kickId + 1 => kickId;
    spork ~ kickShred(kAmp, kickId);
}

// ============ SNARE (brushy) ============
Noise snN => BPF snBP => ADSR snEnv => Gain snG => snBus;
1900.0 => snBP.freq; 0.8 => snBP.Q;
snEnv.set(1::ms, 130::ms, 0.0, 60::ms);
0.0 => snG.gain;

fun void snareShred(float vel, int ghost, dur lag) {
    lag => now;
    if(useSamples) {
        if(ghost) {
            0 => smpSnareGhost.pos;
            vel * smpGhostLvl => smpSnareGhostG.gain;
        } else {
            0 => smpSnare.pos;
            vel * smpSnareLvl => smpSnareG.gain;
        }
    } else {
        vel * 0.28 => snG.gain;
        snEnv.keyOn();
    }
}
fun void snHit(float vel, int ghost) {
    spork ~ snareShred(vel, ghost, snareLag);
}

[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0, 0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0, 0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0]] @=> int snPat[][];

// Ghost brush hits (odd steps = swung)
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,1, 0,0,0,1,0,0,0,0,0,1,0,0,0,0,0,1]] @=> int snGhost[][];

// ============ HATS (soft, shuffled) ============
Noise chN => BPF chBP => ADSR chEnv => Gain chG => hatBus;
3500.0 => chBP.freq; 1.2 => chBP.Q;
chEnv.set(0.5::ms, 25::ms, 0.0, 10::ms);
0.03 => chG.gain;
chBP => ADSR chOpEnv => Gain chOpG => hatBus;
chOpEnv.set(0.5::ms, 160::ms, 0.0, 90::ms);
0.0 => chOpG.gain;

0 => int openId;
fun void openShred(float vel, int id) {
    if(useSamples) {
        0 => smpHatOpen.pos;
        for(0 => int i; i < 450; i++) {
            if(id != openId) return;
            vel * smpOpenLvl * Math.exp(-i / 1000.0 * 9.0) => smpHatOpenG.gain;
            1::ms => now;
        }
        0.0 => smpHatOpenG.gain;
    } else {
        vel * 0.1 => chOpG.gain;
        chOpEnv.keyOn();
    }
}
0 => int rideId;
fun void rideShred(float vel, int id) {
    if(useSamples) {
        0 => smpRide.pos;
        for(0 => int i; i < 500; i++) {
            if(id != rideId) return;
            vel * smpRideLvl * Math.exp(-i / 1000.0 * 7.0) => smpRideG.gain;
            1::ms => now;
        }
        0.0 => smpRideG.gain;
    } else {
        vel * 0.07 => chOpG.gain;
        chOpEnv.keyOn();
    }
}
fun void rideHit(float vel) {
    rideId + 1 => rideId;
    spork ~ rideShred(vel, rideId);
}
fun void openHit(float vel) {
    openId + 1 => openId;
    spork ~ openShred(vel, openId);
}

fun void hatShred(float vel, dur lag) {
    lag => now;
    if(useSamples) {
        0 => smpHat.pos;
        vel * smpHatLvl => smpHatG.gain;
    } else {
        vel * 0.12 => chG.gain;
        chEnv.keyOn();
    }
}
fun void chHit(float vel) {
    spork ~ hatShred(vel, Math.random2f(0.0, 8.0)::ms);
}

// Quarters at 1, 8ths at 2, swung 16th ghosts at 3 so the shuffle is audible
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0, 1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0],
 [1,0,1,0,1,0,1,0,1,0,1,0,1,0,0,0, 1,0,1,0,1,0,1,0,1,0,0,0,1,0,0,0],
 [1,0,1,1,1,0,1,0,1,0,1,1,1,0,0,1, 1,0,1,0,1,1,0,0,1,0,1,0,1,0,0,1]] @=> int chPat[][];
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0, 0,0,0,0,0,0,1,0,0,0,0,0,0,0,1,0]] @=> int ohPat[][];

// ============ BASS (warm sine + soft triangle, plucked envelope) ============
SinOsc bassOsc => ADSR bassEnv => LPF bassFilt => Gain bassG => Pan2 bassPan;
TriOsc bassTri => bassEnv;
bassPan.left => dryL; bassPan.right => dryR;
0.6 => bassOsc.gain;
0.12 => bassTri.gain;
bassEnv.set(6::ms, 350::ms, 0.55, 90::ms);
600.0 => bassFilt.freq; 1.0 => bassFilt.Q;
0.0 => bassG.gain;
0.0 => float bassAmpTarget;
0.0 => float bassBase;
0.0 => float bassAmpCurrent;
600.0 => float bassFiltTarget;
600.0 => float bassFiltCur;
-1 => int bassOffStep;

// ============ KEYS (Rhodes chords, rolled, voice-led, split left/right) ============
Rhodey kv[4];
LPF keyFilt[2];
Gain keyG[2];
Pan2 keyPan[2];
Gain keyRv => rvIn;
0.6 => keyRv.gain;
for(0 => int i; i < 2; i++) {
    keyFilt[i] => keyG[i] => keyPan[i];
    keyG[i] => keyRv;
    keyPan[i].left => dryL; keyPan[i].right => dryR;
    2600.0 => keyFilt[i].freq; 0.6 => keyFilt[i].Q;
    0.0 => keyG[i].gain;
}
-0.3 => keyPan[0].pan; 0.3 => keyPan[1].pan;
for(0 => int i; i < 4; i++) kv[i] => keyFilt[i % 2];
Rhodey kvM => keyFilt[1];   // melody voice: states the cell in level-2 blocks
float kvBase[4];
0.0 => float kmBase;
0.0 => float tremPhase;
0.0 => float keyAmpTarget;
0.0 => float keyAmpCurrent;
2000.0 => float keyFiltTarget;
2600.0 => float keyFiltCur;
0.0 => float keyLfoPhase;

fun void strumShred(int a, int b, int c, int d, float vel) {
    [a, b, c, d] @=> int v[];
    Math.random2f(0.0, 10.0)::ms => now;
    0 => int down;
    if(Math.random2(0, 9) < 3) 1 => down;
    for(0 => int i; i < 4; i++) {
        i => int k;
        if(down) 3 - i => k;
        Std.mtof(v[k]) => kvBase[k];
        kvBase[k] * wowMul => kv[k].freq;
        vel * (1.0 - k * 0.06) * Math.random2f(0.9, 1.08) => kv[k].noteOn;
        Math.random2f(6.0, 22.0)::ms => now; // rolled, like a player's hand
    }
}
fun void strike(int v[], float vel) {
    spork ~ strumShred(v[0], v[1], v[2], v[3], vel);
}

// ============ LEAD (vibraphone above the Rhodes, quarter-note echo) ============
ModalBar ld => LPF ldFilt => Gain ldDry => Pan2 ldPan;
ldPan.left => dryL; ldPan.right => dryR;
1 => ld.preset; // vibraphone
3200.0 => ldFilt.freq; 0.7 => ldFilt.Q;
0.0 => ldDry.gain;
3200.0 => float ldFiltTarget;
3200.0 => float ldFiltCur;
0.0 => float ldAmpTarget;
0.0 => float ldAmpCurrent;
ldDry => Gain ldRv => rvIn;
0.5 => ldRv.gain;

// Lead delay: quarter note, darkened feedback, wet tapped outside the loop
ldDry => DelayL ldDly => LPF ldDlyF => Gain ldDlyOut => Pan2 ldDlyPan;
ldDlyPan.left => dryL; ldDlyPan.right => dryR;
0.3 => ldDlyPan.pan;
ldDlyF => Gain ldDlyFb => ldDly;
(stepDur * 8) => ldDly.max;
(stepDur * 4) => ldDly.delay; // quarter note delay
0.35 => ldDlyFb.gain;
0.48 => ldDlyOut.gain;
2200.0 => ldDlyF.freq; // darker delay for warmth
0.0 => float dlyBoost;
0.0 => float dlyBoostT;

// ============ VINYL CRACKLE ============
// Clicks arrive in bursts between sparse ticks; hiss and rumble sit underneath
Impulse vinylImp => HPF vinylHP => Gain vinylG => Pan2 vinylPan;
vinylPan.left => dryL; vinylPan.right => dryR;
1500.0 => vinylHP.freq;
Noise vinylHissL => BPF vinylBPL => Gain hissGL => dryL;
Noise vinylHissR => BPF vinylBPR => Gain hissGR => dryR;
5000.0 => vinylBPL.freq; 0.6 => vinylBPL.Q;
5000.0 => vinylBPR.freq; 0.6 => vinylBPR.Q;
0.3 => vinylHissL.gain; 0.3 => vinylHissR.gain;
Noise vinylRumble => LPF vinylLPF => Gain vinylRumbleG => Pan2 rumblePan;
rumblePan.left => dryL; rumblePan.right => dryR;
90.0 => vinylLPF.freq; 1.0 => vinylLPF.Q;
0.0 => vinylG.gain; 0.0 => hissGL.gain; 0.0 => hissGR.gain;
0.0 => vinylRumbleG.gain;

fun void setVinyl(float g, float rumble) {
    g => vinylG.gain; g * 0.33 => hissGL.gain; g * 0.33 => hissGR.gain;
    rumble => vinylRumbleG.gain;
}

fun void vinylShred() {
    0 => int burst;
    while(true) {
        if(burst > 0) {
            Math.random2f(4.0, 24.0)::ms => now;
            burst - 1 => burst;
        } else {
            Math.random2f(60.0, 380.0)::ms => now;
            if(Math.random2(0, 8) == 0) Math.random2(8, 40) => burst;
        }
        if(vinylG.gain() > 0.0) {
            Math.random2f(0.2, 1.0) => float a;
            if(Math.random2(0, 12) == 0) a * 2.0 => a; // occasional bigger pop
            if(Math.random2(0, 1)) -1.0 *=> a;
            Math.random2f(-0.8, 0.8) => vinylPan.pan;
            a => vinylImp.next;
        }
    }
}
spork ~ vinylShred();

// ============ CONTROL GLIDES (every 1 ms) ============
// The sequencer only sets targets; cutoffs and bus levels move here.
fun void glideShred() {
    0 => int tick;
    while(true) {
        bassAmpCurrent + (bassAmpTarget - bassAmpCurrent) / 860.0 => bassAmpCurrent;
        bassAmpCurrent * duck => bassG.gain;
        bassFiltCur + (bassFiltTarget - bassFiltCur) / 530.0 => bassFiltCur;
        bassFiltCur => bassFilt.freq;
        if(bassFiltTarget > 400.0) bassFiltTarget * 0.9999545 => bassFiltTarget;

        0.0008 => float keyLfoRate;
        if(arrLevel >= 3) keyLfoRate * 1.4 => keyLfoRate;
        if(phraseBar % 4 == 2) keyLfoRate * 1.3 => keyLfoRate;
        if(phraseBar >= 12) keyLfoRate * 0.7 => keyLfoRate;
        keyLfoPhase + keyLfoRate / 44.0 => keyLfoPhase;
        keyAmpCurrent + (keyAmpTarget - keyAmpCurrent) / 1200.0 => keyAmpCurrent;
        keyAmpCurrent * 2.5 => float kg; // Rhodey output is quiet: bus make-up
        tremPhase + 0.0301 => tremPhase;
        kg * duck => kg;
        kg * (1.0 + 0.2 * Math.sin(tremPhase)) => keyG[0].gain;
        kg * (1.0 - 0.2 * Math.sin(tremPhase)) => keyG[1].gain;
        duck + (1.0 - duck) / 110.0 => duck;
        tick + 1 => tick;
        if(tick % 5 == 0) {
            tick / 1000.0 => float tt;
            1.0 + 0.0022 * Math.sin(6.2832 * 0.6 * tt) + 0.0012 * Math.sin(6.2832 * 0.17 * tt + 1.3)
                + 0.0006 * Math.sin(6.2832 * 6.2 * tt + 0.4) => wowMul;
            for(0 => int i; i < 4; i++) if(kvBase[i] > 0.0) kvBase[i] * wowMul => kv[i].freq;
            if(kmBase > 0.0) kmBase * wowMul => kvM.freq;
            if(bassBase > 0.0) { bassBase * wowMul => bassOsc.freq; bassBase * wowMul => bassTri.freq; }
        }
        if(keyAmpTarget > 0.005) keyAmpTarget * 0.9999818 => keyAmpTarget;
        keyFiltCur + ((keyFiltTarget + Math.sin(keyLfoPhase) * 300.0) - keyFiltCur) / 1500.0 => keyFiltCur;
        keyFiltCur => keyFilt[0].freq; keyFiltCur => keyFilt[1].freq;
        if(keyFiltTarget > 1600.0) keyFiltTarget * 0.9999989 => keyFiltTarget;

        ldAmpCurrent + (ldAmpTarget - ldAmpCurrent) / 1400.0 => ldAmpCurrent;
        ldAmpCurrent => ldDry.gain;
        ldFiltCur + (ldFiltTarget - ldFiltCur) / 2200.0 => ldFiltCur;
        ldFiltCur => ldFilt.freq;
        if(ldFiltTarget > 1600.0) ldFiltTarget * 0.9999773 => ldFiltTarget;

        rvBoost + (rvBoostT - rvBoost) / 600.0 => rvBoost;
        rvMixBase + 0.12 * rvBoost => float mix;
        mix => rvWetL.gain; mix => rvWetR.gain;
        rvFbBase[0] + 0.10 * rvBoost => rvFb1.gain;
        rvFbBase[1] + 0.10 * rvBoost => rvFb2.gain;
        dlyBoost + (dlyBoostT - dlyBoost) / 600.0 => dlyBoost;
        0.35 + 0.25 * dlyBoost => ldDlyFb.gain;
        0.48 + 0.25 * dlyBoost => ldDlyOut.gain;

        hpfCur + (hpfTarget - hpfCur) / 40.0 => hpfCur;
        hpfCur => hpfL.freq; hpfCur => hpfR.freq;

        volCur + (volume - volCur) / 150.0 => volCur;
        masterGain + (masterTarget - masterGain) / 2900.0 => masterGain;
        masterGain * volCur * 1.87 => float mg;
        mg => masterL.gain; mg => masterR.gain;

        1::ms => now;
    }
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
            newScale % 4 => scaleType;
            newSeed % 256 => seed;
            (seed / 9) % progs.cap() => progIdx;
            -1 => phraseBar; // the advance below lands it on bar 0
            0 => chordIdx;
            0 => phraseRepeat;
            0 => formPass;
            0 => keyShift;
            0 => chordMod;
            for(0 => int ci; ci < 4; ci++) -1 => chordSub[ci];
            progs[progIdx][0] => chordRoot;
            0 => pushed;
            -1 => keysChord;
            generateMotif();
        }

        if(newTs != lastEventTs && newTs > 0) {
            newTs => lastEventTs;

            newEnergy => int ne;
            if(ne > 3) 3 => ne;
            if(ne < 0) 0 => ne;
            // Rises and falls land on the next 4-bar boundary; from silence they apply at once
            if(masterTarget < 0.01) ne => energy;
            else { ne => pendingEnergy; 1 => energyPending; }
            0 => barsSinceEvent;

            // Coming back from silence? Maybe do a dramatic intro
            if(masterTarget < 0.01 && newEnergy >= 2) {
                if((newSeed / 5 + newTs) % 2 == 0) {
                    1 => introActive;
                    0 => introBar;
                    if((newSeed / 3 + newTs / 2) % 2 == 0) 2 => introLen;
                    else 4 => introLen;
                    setHPF(introHpf);
                }
            }

            1.0 => masterTarget;

            setVinyl(0.045, 0.004);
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
    nf.write("genre lofi\n");
    nf.write("bpm " + (BPM $ int) + "\n");
    nf.write("tick " + stepCount + "\n");
    nf.write("energy " + energy + "\n");
    nf.write("key " + ((key + keyShift) % 12) + "\n");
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

// Lead pitch for a chord-relative degree, in the register nearest the last note
fun int leadNote(int deg) {
    note(chordRoot, 5) => int lr;
    while(lr - leadAnchor > 6) lr - 12 => lr;
    while(leadAnchor - lr > 6) lr + 12 => lr;
    if(lr < 62) lr + 12 => lr;
    if(lr > 73) lr - 12 => lr;
    lr => leadAnchor;
    return lr + note(chordRoot + deg, 5) - note(chordRoot, 5);
}

spork ~ glideShred();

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

        // Advance chord progression
        phraseBar + 1 => phraseBar;
        if(phraseBar >= 16) {
            0 => phraseBar;
            phraseRepeat + 1 => phraseRepeat;
            phraseRepeat % 4 => formPass;
            0 => keyShift;
            if(formPass == 2) 5 => keyShift;
            -1 => keysChord;
            // Chord substitution: every 3rd phrase, surprise one chord
            for(0 => int ci; ci < 4; ci++) -1 => chordSub[ci];
            if(phraseRepeat % 3 == 2 && energy >= 2) {
                (seed * 13 + phraseRepeat) % 4 => int subIdx;
                // Jazz sub: diatonic chord a 3rd up (I->iii, ii->IV, IV->vi)
                (progs[progIdx][subIdx] + 2) % 7 => int sub;
                if(!isDim(sub)) sub => chordSub[subIdx];
            }
            // Each pass uses a different layer plan so the track evolves
            if(motifGenerated) setArrangement();
        }
        phraseBar / 4 => chordIdx;
        chordAt(phraseBar) => chordRoot;
        slotMod(phraseBar) => chordMod;
        chordRoot + 10 * chordMod => chordId;
        setChordPcs(chordRoot);

        if(energyPending && phraseBar % 4 == 0) {
            pendingEnergy => energy;
            0 => energyPending;
        }
        if(barsSinceEvent > 8 && energy > 0 && phraseBar % 4 == 0) {
            energy - 1 => energy;
            0 => barsSinceEvent;
            if(energy < 1) {
                0.0 => ldAmpTarget;
                0.0 => bassAmpTarget;
            }
        }

        // Fade out when idle — no auto-evolution, just graceful silence
        if(barsSinceEvent > 10 && energy == 0) {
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
                // DROP — full groove lands
                0 => introActive;
                20.0 => hpfTarget;
                0.0 => rvBoostT => rvBoost;
            } else {
                0.8 => rvBoostT;
            }
        }

        // ---- FX: occasional tension/release ----
        // Trigger at bar 12 (~40% chance), runs 4 bars to end of phrase
        if(fxType == 0 && energy >= 2 && motifGenerated && phraseBar == 12 && !introActive) {
            (seed * 7 + stepCount / 320) % 5 => int fxRoll;
            if(fxRoll <= 1) {
                (seed / 5 + stepCount / 256) % 3 + 1 => fxType;
                0 => fxBar;
                4 => fxLen;
            }
        }
        if(fxType > 0) {
            fxBar + 1 => fxBar;
            if(fxBar > fxLen) {
                0 => fxType; 0 => fxBar;
            } else if(fxType == 2) {
                fxBar $ float / fxLen $ float => rvBoostT;
            } else if(fxType == 3) {
                fxBar $ float / fxLen $ float => dlyBoostT;
            }
        }
    }

    // ---- FILTER / SEND TARGETS (stepped every 16th; the glide shred smooths them) ----
    if(introActive) {
        ((introBar - 1) * 16 + s) $ float / (introLen * 16) $ float => float ip;
        introHpf * (1.0 - ip) * (1.0 - ip) + 20.0 => hpfTarget;
    } else if(fxType == 1) {
        ((fxBar - 1) * 16 + s + 1) $ float / (fxLen * 16) $ float => float fp;
        20.0 + fp * fp * 800.0 => hpfTarget;
    } else {
        20.0 => hpfTarget;
    }
    if(fxType != 2 && !introActive) 0.0 => rvBoostT;
    if(fxType != 3) 0.0 => dlyBoostT;

    // ---- DRUMS: gated by the per-bar drum level; the last half-bar of a pass is bare ----
    0 => drumLvl;
    if(motifGenerated && energy >= 1) drumArr[phraseBar] => drumLvl;
    if(phraseBar == 15 && s >= 8) 0 => drumLvl;
    (phraseBar % 2) * 16 + s => int pat;

    if(drumLvl >= 2 && kPat[energy][pat]) {
        kickVel[s] + jitter(seed * 7919 + stepCount * 31 + 1) => float kv0;
        kickHit(kv0);
    }

    if(drumLvl >= 2 && energy >= 2 && ((drumLvl == 3 && snPat[energy][pat]) || (drumLvl == 2 && s == 8))) {
        0.8 + 0.2 * hatVel[s] + jitter(seed * 7919 + stepCount * 31 + 3) => float sv;
        snHit(sv, 0);
    } else if(drumLvl == 3 && snGhost[energy][pat]) {
        snHit(0.3, 1);
    }

    if(drumLvl >= 1 && chPat[energy][pat]) {
        hatVel[s] + jitter(seed * 7919 + stepCount * 31 + 2) => float hv;
        if(s % 2 == 1) hv * 0.5 => hv;           // swung 16th ghosts
        if(energy == 1) hv * 0.6 => hv;
        if(formPass == 2 || (formPass == 3 && phraseBar >= 12)) rideHit(hv * 0.8);
        else chHit(hv);
    }
    if(drumLvl >= 2 && ohPat[energy][pat]) openHit(0.6);

    // Seed-deterministic per-bar mutations
    if(drumLvl == 3 && energy >= 2) {
        (seed + phraseBar * 7) % 8 => int drumVar;
        if(drumVar < 3 && s == 5 && !chPat[energy][pat]) chHit(0.3);
        if(drumVar >= 5 && s == 11 && !snPat[energy][pat] && !snGhost[energy][pat]) snHit(0.25, 1);
    }

    // Fills: brush roll into the bare half-bar at the end of a pass, flurry every 4 bars
    if(drumLvl >= 2 && drumFill > 0) {
        if(drumFill == 2) {
            if(s >= 2 && s < 8 && !snPat[energy][pat] && !snGhost[energy][pat]) {
                snHit(0.2 + (s $ float) / 8.0 * 0.5, 1);
            }
            if(s >= 2 && s < 8 && !chPat[energy][pat]) chHit(0.3 + (s $ float) / 8.0 * 0.4);
        } else if(s >= 13 && s % 2 == 1 && !snPat[energy][pat] && !snGhost[energy][pat]) {
            snHit(0.2 + (s - 12) / 8.0 * 0.2, 1);
        }
    }

    // ---- ARRANGEMENT: determine what plays this bar ----
    0 => arrLevel;
    if(motifGenerated) arrangement[phraseBar] => arrLevel;
    if(energy < 2) { if(arrLevel > 2) 2 => arrLevel; }
    if(energy == 0) { if(arrLevel > 1) 1 => arrLevel; }

    // ---- BASS (cell-derived, follows arrangement) ----
    if(phraseStep == bassOffStep) { bassEnv.keyOff(); -1 => bassOffStep; }
    if(energy >= 1 && arrLevel >= 1 && motifGenerated) {
        bassLine[phraseStep % PHRASE_LEN] => int bDeg;
        // Sparse bars: roots only on the downbeats
        if(arrLevel == 1 && phraseStep % 16 != 0) REST => bDeg;
        if(bDeg == WALK && (phraseBar == 15 || chordAt(phraseBar + 1) == chordRoot)) REST => bDeg;
        if(bDeg != REST) {
            // Chord root in B1..A#2, passing tones measured from it
            note(chordRoot, 2) => int rr;
            while(rr < 35) rr + 12 => rr;
            while(rr > 46) rr - 12 => rr;
            rr + note(chordRoot + bDeg, 2) - note(chordRoot, 2) => int bMidi;
            if(bDeg == WALK) {
                // Step below the next chord's root, in the same register
                chordAt(phraseBar + 1) => int nr;
                note(nr, 2) => int nrm;
                while(nrm < 35) nrm + 12 => nrm;
                while(nrm > 46) nrm - 12 => nrm;
                nrm - (note(nr, 2) - note(nr - 1, 2)) => bMidi;
            }
            fixAvoid(bMidi) => bMidi;
            Std.mtof(bMidi) => bassBase;
            bassBase * wowMul => bassOsc.freq;
            bassBase * wowMul => bassTri.freq;
            bassEnv.keyOn();
            // Release just before the next bass note (max 6 steps)
            1 => int len;
            while(len < 6 && bassLine[(phraseStep + len) % PHRASE_LEN] == REST) len++;
            if(len > 1) len - 1 => len;
            (phraseStep + len) % PHRASE_LEN => bassOffStep;
            // Bass filter: gentle, opens slightly in bar 3
            if(phraseStep >= 32 && phraseStep < 48) {
                800.0 + Math.random2f(0.0, 200.0) => bassFiltTarget;
            } else {
                500.0 + Math.random2f(0.0, 100.0) => bassFiltTarget;
            }
            0.24 => bassAmpTarget;
        }
    } else {
        0.0 => bassAmpTarget;
    }

    // ---- KEYS (Rhodes, voice-led, comping rhythm, phrase dynamics) ----
    if(motifGenerated) {
        if(s == 0) {
            if(keysChord != chordId) {
                buildVoicing(chordRoot, chordMod, voicing, nextVoicing);
                for(0 => int i; i < 4; i++) nextVoicing[i] => voicing[i];
                chordId => keysChord;
                0 => pushed; // the push guessed a different chord: strike the real one
            }
            // Keys dynamics follow phrase position: gentle, gentle, peak, pull back
            phraseBar % 4 => int barInChord;
            if(barInChord < 2) 0.04 => keyAmpTarget;
            else if(barInChord == 2) 0.07 => keyAmpTarget;
            else 0.03 => keyAmpTarget;
            if(energy >= 3) keyAmpTarget * 1.3 => keyAmpTarget;
            if(energy == 0) keyAmpTarget * 0.8 => keyAmpTarget;
            2000.0 + barInChord * 250.0 => keyFiltTarget;   // filter opens through the chord
            if(!pushed) strike(voicing, 0.55);
            0 => pushed;
        } else if(arrLevel >= 2) {
            // Comping: a softer re-strike, and the classic early "push" into the next chord
            (s == 10 && compType == 1) || (s == 6 && compType == 2) => int restrike;
            if(restrike) strike(voicing, 0.35);
            if(s == 14 && phraseBar != 15 && compType != 1) {
                chordAt(phraseBar + 1) => int nr;
                slotMod(phraseBar + 1) => int nm;
                if(nr + 10 * nm != chordId) {
                    buildVoicing(nr, nm, voicing, nextVoicing);
                    for(0 => int i; i < 4; i++) nextVoicing[i] => voicing[i];
                    nr + 10 * nm => keysChord;
                    strike(voicing, 0.5);
                    1 => pushed;
                }
            }
        }
    }

    // ---- RHODES MELODY: states the cell and its variation in level-2 blocks ----
    if(motifGenerated && arrLevel == 2 && energy >= 2 && phraseBar % 4 < 2) {
        motif[phraseStep % PHRASE_LEN] => int mdeg;
        if(mdeg != REST) {
            leadNote(mdeg) => int mm;
            fixAvoid(mm) => mm;
            if(phraseStep % 4 == 0) snapStrong(mm) => mm;
            settle(mm) => mm;
            Std.mtof(mm) => kmBase;
            kmBase * wowMul => kvM.freq;
            0.5 => kvM.noteOn;
        }
    }

    // ---- LEAD (cell motif, vibraphone, follows arrangement) ----
    if(motifGenerated && arrLevel >= 3) {
        motif[phraseStep % PHRASE_LEN] => int deg;
        motif[(phraseStep + 1) % PHRASE_LEN] => int nextDeg;
        // Motif variation: each repetition of the 4-bar motif gets subtle changes
        phraseBar / 4 => int motifRep;
        0 => int approach;
        if(motifRep == 1 && deg != REST && phraseStep != 56 &&
           (seed + phraseStep + phraseRepeat * 3) % 5 == 0) REST => deg; // drop a note
        if(motifRep == 3 && deg == REST && nextDeg != REST && phraseStep < 63 &&
           (seed + phraseStep + phraseRepeat * 7) % 4 == 0) {
            nextDeg - 1 => deg;                  // approach from below, target untouched
            1 => approach;
        }
        if(deg != REST) {
            leadNote(deg) => int ldMidi;
            if(motifRep == 2 && phraseStep == peakStep && ldMidi + 12 <= 86) ldMidi + 12 => ldMidi; // octave jump on peak
            fixAvoid(ldMidi) => ldMidi;
            if(!approach) {
                if(phraseStep % 4 == 0) snapStrong(ldMidi) => ldMidi;
                // Held: next note is 4+ steps away
                1 => int held;
                for(1 => int g; g < 4; g++) if(motif[(phraseStep + g) % PHRASE_LEN] != REST) 0 => held;
                if(held) settle(ldMidi) => ldMidi;
            }
            Std.mtof(ldMidi) => ld.freq;
            // Velocity: phrase contour
            phraseStep % 16 => int localStep;
            0.45 => float ldVel;
            if(localStep % 4 == 0) 0.6 => ldVel;
            if(phraseStep >= 32 && phraseStep < 48) ldVel * 1.15 => ldVel;
            if(phraseStep >= 48) ldVel * 0.7 => ldVel;
            if(approach) ldVel * 0.6 => ldVel;
            ldVel => ld.noteOn;
            2800.0 + Math.random2f(0.0, 600.0) => ldFiltTarget;
        }
        0.5 => ldAmpTarget;
    } else if(arrLevel < 3) {
        0.0 => ldAmpTarget;
    }

    // Advance phrase step (shared by bass + lead)
    if(motifGenerated) {
        phraseStep + 1 => phraseStep;
        if(phraseStep >= PHRASE_LEN) 0 => phraseStep;
    }

    // ---- SWING ----
    stepDur => dur thisStepDur;
    if(s % 2 == 0) {
        stepDur * 2.0 * swingAmt => thisStepDur;
    } else {
        stepDur * 2.0 * (1.0 - swingAmt) => thisStepDur;
    }

    thisStepDur => now;
    stepCount + 1 => stepCount;
}
