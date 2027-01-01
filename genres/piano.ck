// piano.ck - Beatpilot Neoclassical Piano Engine
// Slow, contemplative, sparse. Left-hand broken chords under a singing melody,
// with a sustain pedal that changes with the harmony.
// Inspired by Satie, Olafur Arnalds, Nils Frahm, Max Richter, Einaudi.
// Uses Salamander Grand Piano samples (CC0) when present, FM synthesis as fallback.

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
me.dir() + "/../samples/piano/" => string smpDir;
0 => int useSamples;

// ============ CLOCK ============
60.0 => float BPM;
(60.0 / BPM / 4.0)::second => dur stepDur;  // 16th note = 250ms
4 => int SUBSTEPS;
stepDur / SUBSTEPS => dur subDur;            // envelope update period (62.5ms)

// ============ STATE ============
0 => int energy;
0 => int key;       // sounding key (tune key plus the pass's modulation)
0 => int keyBase;   // key the tune asked for
0 => int scaleType;
0 => int seed;
0 => int lastEventTs;
0 => int stepCount;
0 => int barsSinceEvent;
0.0 => float masterGain;
0.0 => float masterTarget;
0.8 => float volume;

// ============ PHRASE / SONG STRUCTURE ============
// One chord per bar (4s at 60 BPM). A 16-bar phrase is A A' B A'':
// the A progression (progs) for bars 0-7 and 12-15, a contrasting B
// progression (progsB) for bars 8-11 that leaves the tonic and ends on the
// dominant, so the return of A at bar 12 feels like coming home.
[[0, 5, 3, 4],   // i-VI-iv-V (mournful)
 [0, 3, 4, 0],   // i-iv-v-i (resolved)
 [0, 4, 5, 3],   // i-v-VI-iv (Pachelbel-ish)
 [0, 2, 3, 5],   // i-III-iv-VI (ascending wash)
 [0, 5, 4, 3],   // descending bass line
 [0, 3, 5, 4]]   // unresolved swell
    @=> int progs[][];
[[3, 0, 5, 4],
 [5, 3, 0, 4],
 [5, 3, 0, 4],
 [3, 4, 5, 4],
 [3, 5, 0, 4],
 [5, 3, 1, 4]]
    @=> int progsB[][];
0 => int progIdx;
0 => int chordIdx;
0 => int chordRoot;
0 => int phraseBar;
0 => int phraseRepeat;
0 => int formPass;     // phraseRepeat % 5
0 => int effE;         // left-hand texture level for the current pass
0 => int keepFlag;     // next note is a pickup that rings over the bar line
0 => int scaleBase;      // scale the tune asked for
0 => int midOn;         // this bar changes chord at its midpoint
0 => int melFrom;       // first step barMelMin() looks at
0 => int suspActive;    // a 4-3 suspension is sounding into this bar
0 => int suspRes;       // degree it resolves to on beat 2
0 => int suspMidi;
380 => int keepHold;    // ms a pickup or suspension rings before it is damped
-1 => int pendEnergy;   // energy change waiting for the next 4-bar block

64 => int PHRASE_LEN;
-99 => int REST;
int motif[64];      // A melody (key scale degrees, 0 = tonic; REST = silence)
int motifB[64];     // B melody (contrasting section, bars 8-11)
int bassLine[64];   // bass passing tones (A section), REST = none
0 => int motifGenerated;

// Arrangement: 0 = left hand alone, 1 = + melody, 2 = + melody in octaves.
// One row per pass of the form: statement, development (a 4th up), breakdown
// (the left hand answers the cell, harmony from a new progression), return,
// stripped.
int arrangement[16];
[[1,1,1,1, 1,1,1,1, 1,1,1,1, 1,1,1,1],
 [1,1,1,1, 1,1,1,1, 2,2,2,2, 1,1,1,1],
 [1,1,1,1, 0,0,0,0, 0,0,0,0, 1,1,1,1],
 [2,2,2,2, 1,1,1,1, 2,2,2,2, 2,2,2,2],
 [0,0,0,0, 1,1,1,1, 0,0,0,0, 1,1,1,1]]
    @=> int arrTemplates[][];
[0.9, 1.0, 0.7, 1.15, 0.7] @=> float passDyn[];
[0, 0, 1, 0, 0] @=> int passProg[];

// ============ SCALES ============
// 0: natural minor (default mournful)
// 1: dorian (jazzier minor — major 6th)
// 2: major (warm, Pachelbel)
// 3: melodic minor (raised 6 + 7 — modern classical)
// 4: harmonic minor (dramatic raised 7th)
[[0,2,3,5,7,8,10], [0,2,3,5,7,9,10], [0,2,4,5,7,9,11], [0,2,3,5,7,9,11], [0,2,3,5,7,8,11]]
    @=> int scales[][];
[0,2,3,5,7,8,10] @=> int natMinorScl[];
[0,2,3,5,7,9,10] @=> int dorianScl[];

fun int mod7(int x) { return ((x % 7) + 7) % 7; }

// Chord-scale: in harmonic/melodic minor the raised 7th belongs to the
// dominant (V, vii) only — over every other chord the melody and the chord use
// the lowered form, as in real minor-key writing (no B natural over Eb major).
fun int sclPc(int idx, int root) {
    mod7(root) => int r;
    if(r != 4 && r != 6) {
        if(scaleType == 4) return natMinorScl[idx];
        if(scaleType == 3) return dorianScl[idx];
    }
    return scales[scaleType][idx];
}

// Semitones above the tonic for any scale degree (negative degrees OK)
fun int degSemi(int deg, int root) {
    mod7(deg) => int i;
    (deg - i) / 7 => int o;
    return sclPc(i, root) + o * 12;
}

fun int triadOK(int r) {
    degSemi(r + 2, r) - degSemi(r, r) => int third;
    degSemi(r + 4, r) - degSemi(r, r) => int fifth;
    return (third == 3 || third == 4) && fifth == 7;
}

// Only major or minor triads: a chord that comes out diminished or augmented
// in the current scale moves to the nearest degree that does not.
fun int fixRoot(int r) {
    mod7(r) => int rr;
    if(triadOK(rr)) return rr;
    [1, -2, 2, -1] @=> int alt[];
    for(0 => int k; k < alt.cap(); k++) if(triadOK(mod7(rr + alt[k]))) return mod7(rr + alt[k]);
    return 0;
}

fun float jitter(int n) {
    (n * 1103515245 + 12345) & 0x7fffffff => int h;
    return ((h >> 8) % 1001 - 500) / 10000.0;
}

fun int isCT(int d, int r) {
    mod7(d - r) => int i;
    if(i == 0 || i == 2 || i == 4) return 1;
    return 0;
}

// Nearest chord tone of chord r to degree d; ties go in direction pref
fun int nearCT(int d, int r, int pref) {
    if(isCT(d, r)) return d;
    if(pref == 0) 1 => pref;
    for(1 => int k; k < 4; k++) {
        if(isCT(d + k * pref, r)) return d + k * pref;
        if(isCT(d - k * pref, r)) return d - k * pref;
    }
    return d;
}

// ============ MELODY COMPOSITION ============
// Cell rhythms (16th-step positions within a bar) — quarter/half-note pacing
[[0, 8, 12], [0, 6, 8], [0, 4, 8], [4, 8, 12], [0, 10, 12]] @=> int rhythms[][];

// Non-chord tones are only allowed on weak positions, short, and stepwise
// (passing / neighbour notes). Everything else snaps to a chord tone.
fun void snapPass(int arr[], int ch[]) {
    REST => int prev;
    for(0 => int i; i < 64; i++) {
        if(arr[i] == REST) continue;
        // keep the line in a singable range (about a 12th)
        while(arr[i] > 10) arr[i] - 7 => arr[i];
        while(arr[i] < -3) arr[i] + 7 => arr[i];
        arr[i] => int d;
        ch[i / 16] => int r;
        -1 => int nx;
        for(i + 1 => int j; j < 64 && nx < 0; j++) if(arr[j] != REST) j => nx;
        64 => int endI; if(nx >= 0) nx => endI;
        endI - i => int len;
        if(!isCT(d, r)) {
            0 => int stepwise;
            // a real step: one degree AND at most a whole tone (the augmented
            // 2nd of harmonic minor is a leap, not a passing step)
            if(prev != REST && Math.abs(d - prev) == 1 &&
               Math.abs(degSemi(d, r) - degSemi(prev, r)) <= 2) 1 => stepwise;
            if(nx >= 0 && Math.abs(arr[nx] - d) == 1 &&
               Math.abs(degSemi(arr[nx], r) - degSemi(d, r)) <= 2) 1 => stepwise;
            if(i % 8 == 0 || !stepwise || len >= 4) {
                1 => int dir;
                if(prev != REST && d < prev) -1 => dir;
                nearCT(d, r, dir) => arr[i];
            }
        }
        arr[i] => prev;
    }
}

// One 4-bar section built from a 3-note cell:
// bar 1 = cell, bar 2 = varied cell (sequence / inversion / retrograde)
// anchored on the nearest chord tone, bar 3 = climax (cell up high, then an
// approach note from below), bar 4 = half the cell + cadence, held.
[[48, 56], [50, 58], [52, 60]] @=> int cadPos[][];

fun void composeSection(int arr[], int ch[], int start, int rhy, int lp, int rs, int vt, int cadTarget, int cr) {
    for(0 => int i; i < 64; i++) REST => arr[i];
    rhythms[rhy] @=> int R[];
    nearCT(start, ch[0], 1) => int d0;
    d0 + lp => int d1;
    d1 + rs => int d2;
    d0 => arr[R[0]]; d1 => arr[R[1]]; d2 => arr[R[2]];

    nearCT(d2, ch[1], -1) => int a;
    a + lp => int e1; e1 + rs => int e2;
    if(vt == 1) { a - lp => e1; e1 - rs => e2; }
    if(vt == 2) { a + (d1 - d2) => e1; a + (d0 - d2) => e2; }
    if(a == d0 && e1 == d1 && e2 == d2) { a - lp => e1; e1 - rs => e2; }  // never an exact repeat
    a => arr[16 + R[0]]; e1 => arr[16 + R[1]]; e2 => arr[16 + R[2]];

    d0 + 4 => int pkAim; if(pkAim > 9) 9 => pkAim;
    nearCT(pkAim, ch[2], 1) => int pk;
    if(pk - e2 > 5) nearCT(e2 + 4, ch[2], -1) => pk;
    lp => int l3;
    if(pk + l3 > 10 || pk + l3 < -2) -l3 => l3;
    pk => arr[32]; pk + l3 => arr[36]; pk + l3 + rs => arr[38];
    // step down from the climax into a chord tone, approached from below
    nearCT(pk + l3 + rs - 2, ch[2], -1) => int tg;
    tg - 1 => arr[42]; tg => arr[44];

    nearCT(cadTarget, ch[3], -1) => int cad;
    nearCT(cad + 2, ch[3], 1) => int pre;
    pre => arr[cadPos[cr][0]]; cad => arr[cadPos[cr][1]];
    snapPass(arr, ch);
}

fun void chooseArrangement() {
    arrTemplates[formPass] @=> int t[];
    for(0 => int i; i < 16; i++) t[i] => arrangement[i];
}

0 => int cadRhy;

fun void generateMotif() {
    seed => int s;
    int chA[4]; int chB[4];
    for(0 => int i; i < 4; i++) {
        fixRoot(progs[progIdx][i]) => chA[i];
        fixRoot(progsB[progIdx][i]) => chB[i];
    }
    [2, 1, -1, 2, 3, -2] @=> int leaps[];
    leaps[(s / 3) % leaps.cap()] => int leap1;
    [-1, 0, 1, -1, -2] @=> int resolves[];
    resolves[(s / 7) % resolves.cap()] => int res;
    // a neighbour wobble (back to the first note) makes the variations inaudible
    if(leap1 + res == 0) 0 => res;
    [2, 4, 7, 4] @=> int starts[];
    starts[(s / 11) % starts.cap()] => int st;
    (s / 13) % rhythms.cap() => int rhy;
    (s / 17) % 3 => int vt;
    // A: cadence aims at the tonic. B: starts a 3rd higher, inverted cell,
    // different rhythm, and ends on a half cadence (degree 1 over V).
    (s / 19) % 3 => cadRhy;
    composeSection(motif, chA, st, rhy, leap1, res, vt, 0, cadRhy);
    st + 2 => int stB; if(stB > 6) st => stB;
    composeSection(motifB, chB, stB, (rhy + 2) % rhythms.cap(), -leap1, -res, (vt + 1) % 3, 1, cadRhy);

    // Bass passing tone on beat 4 when the next root is a 3rd+ away and the
    // passing degree is a tone of the current chord (an inversion walk)
    for(0 => int i; i < 64; i++) REST => bassLine[i];
    for(0 => int b; b < 4; b++) {
        chA[b] => int r; chA[(b + 1) % 4] => int nr;
        nr - r => int dd;
        if(dd > 3) dd - 7 => dd;
        if(dd < -3) dd + 7 => dd;
        if(Math.abs(dd) >= 2) {
            1 => int sg; if(dd < 0) -1 => sg;
            nr - sg => int pass;
            if(isCT(pass, r)) pass => bassLine[b * 16 + 12];
        }
    }
    chooseArrangement();
    1 => motifGenerated;
}

// The cell and seed stay fixed across the form; each pass changes one thing
// and the original returns. The seed picks the development (a 4th up, the
// relative major/minor, or a different progression) and the pass order.
fun void startPass() {
    [0, 1, 2, 3, 4] @=> int ordA[];
    [0, 1, 4, 3, 2] @=> int ordB[];
    if((seed / 29) % 2 == 0) ordA[phraseRepeat % 5] => formPass;
    else ordB[phraseRepeat % 5] => formPass;
    keyBase => int k;
    scaleBase => int sc;
    passProg[formPass] => int pp;
    if(formPass == 1) {
        (seed / 23) % 3 => int opt;
        if(opt == 0) 5 +=> k;
        else if(opt == 1) {
            if(scaleBase == 2) { 9 +=> k; 0 => sc; }
            else { 3 +=> k; 2 => sc; }
        }
        else 2 => pp;
    }
    k % 12 => key;
    sc => scaleType;
    (seed % progs.cap() + pp) % progs.cap() => progIdx;
    generateMotif();
}

// Breakdown and stripped passes thin the left hand
fun void setEffE() {
    energy => int e;
    if(formPass == 2) e - 2 => e;
    if(formPass == 4) e - 1 => e;
    if(e < 1 && energy >= 1) 1 => e;
    if(e < 0) 0 => e;
    e => effE;
}

// ============ MASTER BUS + REVERB ============
Gain masterL => HPF fxHPFL => Dyno limL => dac.left;
Gain masterR => HPF fxHPFR => Dyno limR => dac.right;
fun void setHPF(float f) { f => fxHPFL.freq; f => fxHPFR.freq; }
0.5 => fxHPFL.Q => fxHPFR.Q;
setHPF(20.0);
limL.limit(); limR.limit();
0.7 => limL.thresh => limR.thresh;
5::ms => limL.attackTime => limR.attackTime;
100::ms => limL.releaseTime => limR.releaseTime;
0.0 => masterL.gain => masterR.gain;

// Hall: send -> high-pass -> two allpass diffusers -> four prime-length delay
// lines in a ring with damping in each loop. The wet is taken from the lines
// outside the feedback gain, taps 1 and 3 left, 2 and 4 right.
class Allpass {
    Gain in; Gain out; DelayL d; Gain fb; Gain ng;
    fun void init(dur t, float g) {
        t => d.max => d.delay;
        g => fb.gain; -g => ng.gain;
        in => d => fb => in;
        d => out;
        in => ng => out;
    }
}
Gain rvSend => HPF rvHP;
Allpass ap1;
Allpass ap2;
220.0 => rvHP.freq;
ap1.init(5.3::ms, 0.6);
ap2.init(11.3::ms, 0.6);
rvHP => ap1.in;
ap1.out => ap2.in;
Gain rvIn;
ap2.out => rvIn;
0.35 => rvIn.gain;
[0.031, 0.041, 0.053, 0.067] @=> float rvTime[];
[0.6, 0.65, 0.7, 0.75] @=> float rvPole[];
DelayL @ rvD[4];
OnePole @ rvLP[4];
Gain @ rvFb[4];
Gain rvWetL => masterL;
Gain rvWetR => masterR;
0.92 => float RV_FB;
0.5 => rvWetL.gain => rvWetR.gain;
0.3 => rvSend.gain;
for(0 => int i; i < 4; i++) {
    DelayL d; d @=> rvD[i];
    OnePole lp; lp @=> rvLP[i];
    Gain g; g @=> rvFb[i];
    rvTime[i]::second => d.max => d.delay;
    rvPole[i] => lp.pole;
    RV_FB => g.gain;
    rvIn => d => lp => g;
    if(i % 2 == 0) lp => rvWetL; else lp => rvWetR;
}
for(0 => int i; i < 4; i++) rvFb[i] => rvD[(i + 1) % 4];

// ============ PIANO SAMPLES (Salamander Grand Piano, CC0) ============
// 11 keyzones at v8 (medium-forte velocity layer):
// MIDI 36 (C2), 42 (F#2), 48 (C3), 54 (F#3), 60 (C4), 66 (F#4),
// 72 (C5), 78 (F#5), 84 (C6), 90 (F#6), 96 (C7)
// SMP_PER buffers per zone so notes in a zone ring together; a note that has
// to take over a sounding buffer ramps it down first. Each has an envelope so
// the pedal can damp it, and a fixed pan by zone.
[36, 42, 48, 54, 60, 66, 72, 78, 84, 90, 96] @=> int smpMidi[];
5 => int SMP_PER;
11 * SMP_PER => int NUM_SMP;
4.0 => float SMP_GAIN;
0.35 => float PAN_SPREAD;   // low notes left, high notes right
SndBuf @ smpBuf[88];
Envelope @ smpEnv[88];
Pan2 @ smpPan[88];
LPF @ smpLP[88];
float smpAmp[88];
int smpDamp[88];
float smpT[88];
int smpKeep[88];
int smpConn[88];   // 1 = patched into the buses (an unpatched buffer costs no CPU)
for(0 => int i; i < NUM_SMP; i++) {
    SndBuf b; b @=> smpBuf[i];
    Envelope e; e @=> smpEnv[i];
    Pan2 pn; pn @=> smpPan[i];
    LPF sl; sl @=> smpLP[i];
    smpBuf[i] => smpEnv[i] => smpLP[i] => smpPan[i];
    16000.0 => smpLP[i].freq;
    ((i / SMP_PER) / 5.0 - 1.0) * PAN_SPREAD => smpPan[i].pan;
    0.0 => smpEnv[i].value;
    0.0 => smpAmp[i];
    -1.0 => smpT[i];
}

FileIO smpTest;
if(smpTest.open(smpDir + "p60.wav", FileIO.READ)) {
    smpTest.close();
    for(0 => int i; i < NUM_SMP; i++) {
        smpDir + "p" + smpMidi[i / SMP_PER] + ".wav" => string path;
        smpBuf[i].read(path);
        smpBuf[i].samples() => smpBuf[i].pos;  // start silent
    }
    1 => useSamples;
    <<< "Beatpilot [piano]: Salamander samples loaded" >>>;
} else {
    <<< "Beatpilot [piano]: no samples found, using FM synthesis" >>>;
}

// Find nearest sample keyzone for a given MIDI note
fun int nearestZone(int midi) {
    0 => int best;
    1000 => int bestDist;
    for(0 => int i; i < 11; i++) {
        Math.abs(midi - smpMidi[i]) => int d;
        if(d < bestDist) { d => bestDist; i => best; }
    }
    return best;
}

fun int smpActive(int b) {
    return smpEnv[b].value() > 0.003 && smpBuf[b].pos() < smpBuf[b].samples();
}

// Idle buffer first (longest idle), then a damped one, then the oldest note
fun int pickSample(int z) {
    z * SMP_PER => int base;
    base => int best;
    1.0e9 => float bestScore;
    for(0 => int k; k < SMP_PER; k++) {
        base + k => int b;
        smpT[b] => float sc;
        if(!smpActive(b)) sc - 2.0e6 => sc;
        else if(smpDamp[b]) sc - 1.0e6 => sc;
        if(sc < bestScore) { sc => bestScore; b => best; }
    }
    return best;
}

fun void connectSample(int b) {
    if(smpConn[b]) return;
    smpPan[b].left => masterL;
    smpPan[b].right => masterR;
    smpLP[b] => rvSend;
    1 => smpConn[b];
}

fun void startSample(int b, int z, int midi, float vel, int steal) {
    connectSample(b);
    if(steal) {
        5::ms => smpEnv[b].duration;
        0.0 => smpEnv[b].target;
        6::ms => now;
    }
    Math.pow(2.0, (midi - smpMidi[z]) / 12.0) => smpBuf[b].rate;
    0 => smpBuf[b].pos;
    1800.0 + 15000.0 * vel => smpLP[b].freq;   // harder touch, brighter tone
    vel * SMP_GAIN => smpAmp[b];
    0 => smpDamp[b];
    3::ms => smpEnv[b].duration;
    smpAmp[b] => smpEnv[b].target;
}

// ============ PIANO VOICES (FM fallback) ============
// Each voice: FM pair (1:1, slightly inharmonic) + octave and 3rd harmonics
// through an LPF that closes as the note decays, a 2-cent unison partner,
// a hammer click, and a two-stage, pitch-dependent decay (fast then slow,
// high notes die sooner) like a struck string. A sustain pedal (pedalChange)
// damps everything when the harmony changes. Amplitude runs through an
// Envelope so decay/damping steps are smooth ramps, not zipper steps.
16 => int NUM_VOICES;
0.8 => float FM_GAIN;
SinOsc @ vCarr[16];
SinOsc @ vMod[16];
SinOsc @ vDetune[16];
SinOsc @ vHarm2[16];
SinOsc @ vHarm3[16];
LPF @ vFilt[16];
Envelope @ vEnv[16];
Pan2 @ vPan[16];
Noise @ vClick[16];
BPF @ vClickBP[16];
ADSR @ vClickEnv[16];
float vAmp[16];
float vModDepth[16];
float vFiltCutoff[16];
float vRestCut[16];
float vFreq[16];
float vHarm2Amp[16];
float vDecE[16];
float vDecL[16];
int vAge[16];
int vDamp[16];
int vMidi[16];
int vKeep[16];
int vConn[16];      // 1 = patched into the buses (idle voices cost no CPU)

for(0 => int i; i < NUM_VOICES; i++) {
    SinOsc co; co @=> vCarr[i];
    SinOsc mo; mo @=> vMod[i];
    SinOsc de; de @=> vDetune[i];
    SinOsc h2; h2 @=> vHarm2[i];
    SinOsc h3; h3 @=> vHarm3[i];
    LPF lp; lp @=> vFilt[i];
    Envelope en; en @=> vEnv[i];
    Pan2 pn; pn @=> vPan[i];
    Noise n; n @=> vClick[i];
    BPF bp; bp @=> vClickBP[i];
    ADSR ce; ce @=> vClickEnv[i];

    vMod[i] => vCarr[i];
    2 => vCarr[i].sync;
    vCarr[i] => vFilt[i] => vEnv[i];
    vDetune[i] => vFilt[i];
    vHarm2[i] => vFilt[i];
    vHarm3[i] => vFilt[i];
    vClick[i] => vClickBP[i] => vClickEnv[i];
    vPan[i].left => masterL;
    vPan[i].right => masterR;

    0.35 => vCarr[i].gain;
    0.12 => vDetune[i].gain;
    0.0 => vMod[i].gain;
    0.0 => vHarm2[i].gain;
    0.0 => vHarm3[i].gain;
    0.8 => vFilt[i].Q;
    3000.0 => vFilt[i].freq;
    0.0 => vEnv[i].value;
    subDur => vEnv[i].duration;
    0.0 => vAmp[i];
    0.0 => vModDepth[i];
    0.0 => vHarm2Amp[i];
    3000.0 => vFiltCutoff[i];
    -1 => vMidi[i];

    0.0 => vClick[i].gain;
    1800.0 => vClickBP[i].freq;
    2.0 => vClickBP[i].Q;
    vClickEnv[i].set(0.3::ms, 5::ms, 0.0, 3::ms);
}

// Re-strike a key that is still sounding on its own voice (like a real
// piano string); otherwise take the quietest voice.
fun int allocVoice(int midi) {
    for(0 => int v; v < NUM_VOICES; v++) if(vMidi[v] == midi && vAmp[v] > 0.001) return v;
    0 => int best;
    100.0 => float bestA;
    for(0 => int v; v < NUM_VOICES; v++) {
        vAmp[v] => float a;
        if(vDamp[v]) a * 0.2 => a;
        if(a < bestA) { a => bestA; v => best; }
    }
    return best;
}

fun void triggerNote(int midi, float vel) {
    if(midi < 21 || midi > 108) return;
    if(useSamples) {
        nearestZone(midi) => int z;
        pickSample(z) => int b;
        smpActive(b) => int busy;
        now / second => smpT[b];
        keepFlag => smpKeep[b];
        if(busy) spork ~ startSample(b, z, midi, vel, 1);
        else startSample(b, z, midi, vel, 0);
        return;
    }
    allocVoice(midi) => int v;
    if(!vConn[v]) {
        vEnv[v] => vPan[v]; vEnv[v] => rvSend;
        vClickEnv[v] => vPan[v]; vClickEnv[v] => rvSend;
        1 => vConn[v];
    }
    midi => vMidi[v];
    Math.max(-1.0, Math.min(1.0, (midi - 66) / 30.0)) * PAN_SPREAD => vPan[v].pan;
    0 => vDamp[v];
    keepFlag => vKeep[v];
    0 => vAge[v];
    Std.mtof(midi) => float f;
    f => vFreq[v];
    f => vCarr[v].freq;
    f * 1.0012 => vDetune[v].freq;          // ~2 cents: unison strings
    f * 1.001 => vMod[v].freq;
    f * (0.5 + vel * 1.2) => vModDepth[v];   // harder = brighter attack
    f * 2.002 => vHarm2[v].freq;             // stretched octave
    vel * 0.20 => vHarm2Amp[v];
    vHarm2Amp[v] => vHarm2[v].gain;
    f * 3.005 => vHarm3[v].freq;
    vHarm2Amp[v] * 0.45 => vHarm3[v].gain;
    f * (3.0 + vel * 4.0) => vFiltCutoff[v];
    if(vFiltCutoff[v] > 7000.0) 7000.0 => vFiltCutoff[v];
    vFiltCutoff[v] => vFilt[v].freq;
    f * 3.0 => vRestCut[v];
    if(vRestCut[v] < 350.0) 350.0 => vRestCut[v];
    // Two-stage decay in dB/s, faster for higher notes
    1.0 + (midi - 36) * 0.08 => float dl;
    if(dl < 0.9) 0.9 => dl;
    Math.pow(10.0, -dl / 20.0 / 16.0) => vDecL[v];
    Math.pow(10.0, -dl * 2.5 / 20.0 / 16.0) => vDecE[v];
    vel => vAmp[v];
    4::ms => vEnv[v].duration;
    vel * FM_GAIN => vEnv[v].target;
    vel * 0.14 => vClick[v].gain;
    f * 3.0 => vClickBP[v].freq;
    if(vClickBP[v].freq() > 4500.0) 4500.0 => vClickBP[v].freq;
    vClickEnv[v].keyOn();
}

// Sustain pedal change: everything already sounding is damped
fun void releaseKept() {
    keepHold::ms => now;
    380 => keepHold;
    for(0 => int v; v < NUM_VOICES; v++) if(vKeep[v]) { 1 => vDamp[v]; 0 => vKeep[v]; }
    for(0 => int i; i < NUM_SMP; i++) if(smpKeep[i]) { 1 => smpDamp[i]; 0 => smpKeep[i]; }
}

// A pickup note keeps ringing over the bar line and is damped half a beat later
fun void pedalChange() {
    0 => int kept;
    for(0 => int v; v < NUM_VOICES; v++) if(vAmp[v] > 0.0) { if(vKeep[v]) 1 => kept; else 1 => vDamp[v]; }
    for(0 => int i; i < NUM_SMP; i++) if(smpAmp[i] > 0.0) { if(smpKeep[i]) 1 => kept; else 1 => smpDamp[i]; }
    if(kept) spork ~ releaseKept();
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
        newKey % 12 => keyBase;
        newScale % scales.cap() => scaleBase;
        newSeed % 256 => seed;
        -1 => phraseBar; // the advance below lands it on bar 0
        0 => chordIdx;
        0 => phraseRepeat;
        startPass();
        progs[progIdx][0] => chordRoot;
        }

        if(newTs != lastEventTs && newTs > 0) {
            newTs => lastEventTs;

            newEnergy => int ne;
            if(ne > 3) 3 => ne;
            if(ne < 0) 0 => ne;
            if(energy == 0 || masterTarget < 0.01) { ne => energy; -1 => pendEnergy; }
            else ne => pendEnergy;
            0 => barsSinceEvent;
            1.0 => masterTarget;
        }
    }
}

// ============ LEFT HAND ============
// lh[0] = bass, lh[1..3] = upper voices low -> high. Voicings are voice-led:
// each chord takes the inversion closest to the previous one, kept below
// the melody.
int lh[4];
0 => int barMelMask;   // pitch classes the melody uses in the current bar
int upPrev[3];
0 => int haveUpPrev;
-1 => int bassPrev;

[[0,1,2,3, 2,1,2,3], [0,2,1,3, 1,2,3,2], [0,1,3,2, 3,1,2,1]] @=> int pat8[][];
[[0,1,2,3, 1,2,3,2, 0,1,2,3, 2,3,1,2],
 [0,2,1,3, 2,1,3,1, 0,2,1,3, 2,1,3,2],
 [0,1,2,1, 3,1,2,1, 0,1,2,1, 3,2,1,2]] @=> int pat16[][];

fun int inB() { if(phraseBar >= 8 && phraseBar < 12) return 1; return 0; }

fun void buildVoicing(int melMin) {
    chordRoot => int r;
    (key + degSemi(r, r)) % 12 => int rpc;
    (key + degSemi(r + 2, r)) % 12 => int p0;
    (key + degSemi(r + 4, r)) % 12 => int p1;
    (key + degSemi(r + 6, r)) % 12 => int sev;
    (key + degSemi(r + 8, r)) % 12 => int nin;
    // colour tone candidates: 7th / add9 (order by seed; maj7 prefers add9),
    // then a doubled root. A colour a semitone from any melody note in this
    // bar, or a b9 over the root, is not allowed.
    int cand[3]; int cpen[3];
    sev => cand[0]; nin => cand[1];
    if((seed / 19) % 2 == 1 || ((sev - rpc) + 12) % 12 == 11) { nin => cand[0]; sev => cand[1]; }
    rpc => cand[2];
    0 => cpen[0]; 1 => cpen[1]; 3 => cpen[2];
    67 => int hi;
    if(melMin > 0 && melMin - 2 < hi) melMin - 2 => hi;
    if(hi < 58) 58 => hi;
    -1 => int bb; -1 => int b0; -1 => int b1; -1 => int b2; 100000 => int bc;
    // bass (chord root, E1..D3) and the three upper voices are chosen
    // together: least total motion from the previous chord, kept in register
    for(33 => int bs; bs <= 50; bs++) {
        if(bs % 12 != rpc) continue;
        0 => int bcost;
        if(bassPrev < 0) Math.abs(bs - 41) => bcost; else Math.abs(bs - bassPrev) => bcost;
        if(bs < 36) bcost + 4 => bcost;
        bs + 3 => int lo; if(lo < 47) 47 => lo;
        for(0 => int c; c < 3; c++) {
            cand[c] => int pc;
            if(c < 2) {
                if(((pc - rpc) + 12) % 12 == 1) continue;
                if(((barMelMask >> ((pc + 1) % 12)) & 1) || ((barMelMask >> ((pc + 11) % 12)) & 1) || ((barMelMask >> ((pc + 6) % 12)) & 1)) continue;
            }
            for(lo => int x; x <= hi; x++) {
                if(x % 12 != p0) continue;
                for(lo => int y; y <= hi; y++) {
                    if(y % 12 != p1) continue;
                    for(lo => int z; z <= hi; z++) {
                        if(z % 12 != pc || z == x || z == y) continue;
                        int t[3]; x => t[0]; y => t[1]; z => t[2];
                        for(0 => int i; i < 2; i++) for(0 => int j; j < 2 - i; j++)
                            if(t[j] > t[j+1]) { t[j] => int tmp; t[j+1] => t[j]; tmp => t[j+1]; }
                        if(t[2] - t[0] > 15) continue;
                        if(t[1] - t[0] < 3 || t[2] - t[1] < 3) continue;  // no seconds in the LH
                        bcost + cpen[c] => int cost;
                        if(t[2] - t[0] > 12) cost + 2 => cost;
                        if(haveUpPrev) {
                            for(0 => int k; k < 3; k++) Math.abs(t[k] - upPrev[k]) +=> cost;
                        }
                        Math.abs(t[1] - 57) / 3 +=> cost;   // gravity: stay mid-register
                        if(cost < bc) { cost => bc; bs => bb; t[0] => b0; t[1] => b1; t[2] => b2; }
                    }
                }
            }
        }
    }
    if(bb < 0) {
        // fallback: root position triad above a C2-octave bass
        36 + (rpc + 12 - 0) % 12 => bb;
        bb + 12 + ((p0 - rpc) + 12) % 12 => b0;
        bb + 12 + ((p1 - rpc) + 12) % 12 => b1;
        bb + 24 => b2;
    }
    bb => bassPrev;
    bb => lh[0]; b0 => lh[1]; b1 => lh[2]; b2 => lh[3];
    b0 => upPrev[0]; b1 => upPrev[1]; b2 => upPrev[2];
    1 => haveUpPrev;
}

fun void rollUpper(float vel, int withBass) {
    if(withBass) { triggerNote(lh[0], vel * 1.2); 45::ms => now; }
    triggerNote(lh[1], vel);
    40::ms => now;
    triggerNote(lh[2], vel * 0.92);
    40::ms => now;
    triggerNote(lh[3], vel * 0.88);
}

// Phrase-level dynamics: A softer, B the high point, last bar dies away
fun float dynamics() {
    [0.8, 0.9, 1.2, 0.95] @=> float sec[];
    [0.96, 0.92, 1.08, 0.86] @=> float inBar[];
    sec[phraseBar / 4] * inBar[phraseBar % 4] * passDyn[formPass] => float d;
    if(phraseBar == 15) d * 0.85 => d;
    return d;
}

fun void playLeftHand(int s) {
    dynamics() => float dyn;
    1.0 + jitter(seed * 7919 + stepCount * 31) * 2.0 => float jb;
    1.0 + jitter(seed * 7919 + stepCount * 31 + 1) * 2.0 => float ju;
    if(effE == 0) {
        if(s == 0) spork ~ rollUpper(0.18 * dyn, 1);
        return;
    }
    if(effE == 1) {
        // Satie: bass on beat 1, soft rolled chord on beat 2
        if(s == 0) triggerNote(lh[0], 0.36 * jb * dyn);
        if(s == 4) spork ~ rollUpper(0.20 * ju * dyn, 0);
        if(s == 10 && phraseBar % 2 == 1) triggerNote(lh[2], 0.14 * ju * dyn);
    } else {
        int idx;
        float v;
        if(effE == 2) {
            if(s % 2 == 1) return;
            pat8[(seed + inB()) % pat8.cap()][s / 2] => idx;
            0.20 => v;
        } else {
            pat16[(seed + inB()) % pat16.cap()][s] => idx;
            0.16 => v;
            if(s % 2 == 1) 0.13 => v;
        }
        if(s % 4 == 0) v + 0.03 => v;
        if(idx == 0) {
            0.34 => v;
            if(s != 0) 0.26 => v;
        }
        lh[idx] => int m;
        // bass passing tone into the next chord (A sections, beat 4)
        if(idx == 0 && s == 12 && !inB()) {
            bassLine[(phraseBar % 4) * 16 + 12] => int pd;
            if(pd != REST) {
                key + 36 + degSemi(pd, chordRoot) => int pm;
                while(pm - lh[0] > 6) pm - 12 => pm;
                while(lh[0] - pm > 6) pm + 12 => pm;
                while(pm < 33) pm + 12 => pm;
                pm => m;
            }
        }
        if(idx == 0) triggerNote(m, v * jb * dyn);
        else triggerNote(m, v * ju * dyn);
        if(effE == 3 && s == 0 && lh[0] - 12 >= 33) triggerNote(lh[0] - 12, 0.22 * dyn);
    }
}

// ============ RIGHT HAND (melody) ============
0 => int melTonic;
fun void setMelTonic() {
    58 + (key + 2) % 12 => melTonic;
}

fun int melMidi(int deg) { return melTonic + degSemi(deg, chordRoot); }

fun int barMelMin() {
    0 => barMelMask;
    motif @=> int arr[];
    if(inB()) motifB @=> arr;
    1000 => int mn;
    (phraseBar % 4) * 16 => int o;
    for(melFrom => int i; i < 16; i++) {
        arr[o + i] => int d;
        if(d != REST) {
            melMidi(d) => int m;
            if(m < mn) m => mn;
            barMelMask | (1 << (m % 12)) => barMelMask;
            if(phraseBar / 4 == 3 && melMidi(d - 1) < mn) melMidi(d - 1) => mn; // ornaments
        }
    }
    if(suspActive) barMelMask | (1 << (suspMidi % 12)) => barMelMask;
    if(mn == 1000) return -1;
    return mn;
}

fun void playMelody(int s, int arrLevel) {
    motif @=> int arr[];
    if(inB()) motifB @=> arr;
    (phraseBar % 4) * 16 + s => int idx;
    phraseBar / 4 => int rep;
    arr[idx] => int deg;
    if(suspActive) {
        if(s == 0) { deg => suspRes; REST => deg; }
        else if(s == 4) suspRes => deg;
    }
    0 => int grace;
    // rep 1 (A'): leave out one weak note after the cell bar — a question rather
    // than a statement
    if(rep == 1 && deg != REST && !suspActive && phraseBar % 4 != 0 && s % 8 != 0 &&
       (seed + idx + phraseRepeat * 3) % 4 == 0) REST => deg;
    // later passes end A' open: up a chord tone instead of home
    if(rep == 1 && formPass > 0 && idx == cadPos[cadRhy][1] && deg != REST) nearCT(deg + 2, chordRoot, 1) => deg;
    // rep 3 (A''): approach notes from a step below into selected notes
    if(rep == 3 && deg == REST && (s == 6 || s == 14) && idx + 2 < 64 && arr[idx + 2] != REST &&
       arr[idx + 1] == REST && arr[idx - 1] == REST && (seed + phraseBar + phraseRepeat + s / 8) % 2 == 0) {
        arr[idx + 2] - 1 => deg;
        1 => grace;
    }
    if(midOn && s >= 8 && !grace && deg != REST) nearCT(deg, chordRoot, 1) => deg;
    if(deg == REST) return;
    melMidi(deg) => int midi;
    0.46 * dynamics() => float vel;
    if(s % 8 == 0) vel + 0.04 => vel;
    vel + (deg - 3) * 0.012 => vel;          // the line swells as it climbs
    if(grace) vel * 0.7 => vel;
    if(energy == 1) vel * 0.85 => vel;
    if(energy == 3) vel * 1.08 => vel;
    jitter(seed * 7919 + stepCount * 31 + 2) + vel => vel;
    if(vel > 0.75) 0.75 => vel;
    if(vel < 0.15) 0.15 => vel;
    triggerNote(midi, vel);
    if(arrLevel >= 2 && !grace) {
        if(midi + 12 <= 90) triggerNote(midi + 12, vel * 0.55 * (1.0 + jitter(seed * 7919 + stepCount * 31 + 3) * 2.0));
        else triggerNote(midi - 12, vel * 0.5);
    }
}

fun int rawChord(int bar) {
    bar % 4 => int ci;
    progs[progIdx][ci] => int raw;
    if(bar >= 8 && bar < 12) progsB[progIdx][ci] => raw;
    return raw;
}

// Passes with a quiet right hand: the left hand answers the cell an octave down
fun void playAnswer(int s) {
    motif @=> int arr[];
    if(inB()) motifB @=> arr;
    arr[(phraseBar % 4) * 16 + s] => int deg;
    if(deg == REST) return;
    if(midOn && s >= 8) nearCT(deg, chordRoot, 1) => deg;
    0.3 * dynamics() * (1.0 + jitter(seed * 7919 + stepCount * 31 + 5) * 2.0) => float vel;
    triggerNote(melMidi(deg) - 12, vel);
}

// Anacrusis: the step below the next section's first note, ringing into the new bar
fun void playPickup() {
    motif @=> int arr[];
    if(phraseBar == 7) motifB @=> arr;
    arr[0] => int d;
    if(d == REST) return;
    fixRoot(rawChord(phraseBar + 1)) => int nr;
    0.3 * dynamics() => float vel;
    1 => keepFlag;
    triggerNote(melTonic + degSemi(d - 1, nr), vel);
    0 => keepFlag;
}

// 4-3 suspension: the melody note a step above the next bar's first note is
// prepared in this bar, held over the bar line and resolves down on beat 2
fun void planSusp(int arrLevel) {
    phraseBar + 1 => int nb;
    if(nb >= 16 || formPass == 0 || arrLevel < 1 || midOn) return;
    if((seed + phraseRepeat * 5 + phraseBar * 3) % 5 != 0) return;
    if(arrangement[nb] < 1 || (phraseRepeat % 3 == 2 && nb >= 4 && nb < 8)) return;
    motif @=> int cur[];
    if(inB()) motifB @=> cur;
    motif @=> int nxt[];
    if(nb >= 8 && nb < 12) motifB @=> nxt;
    (phraseBar % 4) * 16 => int co;
    (nb % 4) * 16 => int no;
    for(12 => int k; k < 16; k++) if(cur[co + k] != REST) return;
    nxt[no] => int r;
    if(r == REST) return;
    for(1 => int k; k < 5; k++) if(nxt[no + k] != REST) return;
    fixRoot(rawChord(nb)) => int nr;
    r + 1 => int sd;
    if(isCT(sd, nr) || !isCT(r, nr) || !isCT(sd, chordRoot)) return;
    melTonic + degSemi(sd, chordRoot) => int sm;
    sm - (melTonic + degSemi(r, nr)) => int gap;
    if(gap < 1 || gap > 2) return;
    1 => suspActive; r => suspRes; sm => suspMidi; 1000 => keepHold;
    1 => keepFlag;
    triggerNote(sm, 0.4 * dynamics());
    0 => keepFlag;
}

// The right hand sits a few milliseconds behind the left
fun void playRH(int s, int arrLevel, int answer) {
    (18.0 + jitter(seed * 7919 + stepCount * 31 + 4) * 300.0)::ms => now;
    if(answer) { playAnswer(s); return; }
    if(arrLevel < 1) return;
    if(s == 12) planSusp(arrLevel);
    if(s == 14 && !suspActive && phraseBar % 4 == 3 && phraseBar < 15 && formPass > 0 && arrangement[phraseBar + 1] >= 1 &&
       (seed + phraseRepeat + phraseBar) % 2 == 0) playPickup();
    playMelody(s, arrLevel);
}

fun void computeChord() {
    phraseBar % 4 => chordIdx;
    phraseBar => int bar;
    // stripped pass: a bar without melody holds the previous bar's chord
    if(formPass == 4 && arrangement[phraseBar] == 0 && phraseBar % 2 == 1) phraseBar - 1 => bar;
    rawChord(bar) => int raw;
    // Substitution every 3rd pass through the phrase: in A' one inner chord
    // moves down a 3rd (shares two tones, so the melody still fits)
    if(phraseRepeat % 3 == 2 && bar >= 4 && bar < 8 &&
       bar % 4 == 1 + (seed * 13 + phraseRepeat) % 2 && fixRoot(raw - 2) == mod7(raw - 2)) raw - 2 => raw;
    fixRoot(raw) => chordRoot;
}

// ============ MAIN SEQUENCER ============
<<< "Beatpilot [piano]: ready" >>>;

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
    nf.write("genre piano\n");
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

while(true) {
    stepCount % 16 => int s;
    if(s == 1) writeNow(); // after the bar boundary settled

    // Bar boundary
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
            startPass();
        }
        computeChord();

        // Energy decay
        if(pendEnergy >= 0 && phraseBar % 4 == 0) {
            pendEnergy => energy;
            -1 => pendEnergy;
        }
        if(barsSinceEvent > 8 && energy > 0 && phraseBar % 4 == 0) {
            energy - 1 => energy;
            0 => barsSinceEvent;
        }
        if(barsSinceEvent > 12 && energy == 0) 0.0 => masterTarget;

        setEffE();
        0 => midOn;
        if((phraseBar == 6 || phraseBar == 14) && formPass > 0 && chordRoot != fixRoot(4)) 1 => midOn;
        // Pedal change with the harmony, then voice the new chord
        pedalChange();
        if(motifGenerated) {
            setMelTonic();
            buildVoicing(barMelMin());
        }
    }

    // Second chord of a pre-cadence bar, pedalled with the change
    if(s == 8) {
        if(midOn && motifGenerated) {
            fixRoot(4) => chordRoot;
            pedalChange();
            8 => melFrom;
            buildVoicing(barMelMin());
            0 => melFrom;
        }
        0 => suspActive;
    }

    // ---- ARRANGEMENT ----
    0 => int arrLevel;
    if(motifGenerated) arrangement[phraseBar] => arrLevel;
    if(energy < 1) 0 => arrLevel;
    if(energy < 2 && arrLevel > 1) 1 => arrLevel;

    if(motifGenerated) {
        playLeftHand(s);
        spork ~ playRH(s, arrLevel, formPass == 2 && arrangement[phraseBar] == 0 && energy >= 2);
    }

    // ---- SUBSTEP ENVELOPE UPDATES ----
    // Rubato: the last beat of each 4-bar phrase broadens, the end of the
    // 16-bar phrase slows down more (ritardando)
    stepDur => dur thisStepDur;
    if(phraseBar % 4 == 3 && s >= 12) thisStepDur * 1.1 => thisStepDur;
    if(phraseBar == 15 && s >= 8) thisStepDur * (1.0 + (s - 7) * 0.045) => thisStepDur;
    thisStepDur / SUBSTEPS => dur thisSub;
    for(0 => int sub; sub < SUBSTEPS; sub++) {
        for(0 => int v; v < NUM_VOICES; v++) {
            if(vAmp[v] <= 0.0) continue;
            if(vAge[v] == 0) { 1 => vAge[v]; continue; }  // let the attack land
            vAge[v] + 1 => vAge[v];
            if(vDamp[v]) vAmp[v] * 0.72 => vAmp[v];
            else if(vAge[v] < 8) vAmp[v] * vDecE[v] => vAmp[v];
            else vAmp[v] * vDecL[v] => vAmp[v];
            if(vAmp[v] < 0.0005) {
                0.0 => vAmp[v]; -1 => vMidi[v];
                0.0 => vEnv[v].value;
                vEnv[v] =< vPan[v]; vEnv[v] =< rvSend; vClickEnv[v] =< vPan[v]; vClickEnv[v] =< rvSend; 0 => vConn[v];
                continue;
            }
            thisSub => vEnv[v].duration;
            vAmp[v] * FM_GAIN => vEnv[v].target;
            vModDepth[v] * 0.85 => vModDepth[v];
            vModDepth[v] => vMod[v].gain;
            vHarm2Amp[v] * vDecL[v] * 0.993 => vHarm2Amp[v];  // overtones fade first
            vHarm2Amp[v] => vHarm2[v].gain;
            vHarm2Amp[v] * 0.45 => vHarm3[v].gain;
            vFiltCutoff[v] + (vRestCut[v] - vFiltCutoff[v]) * 0.05 => vFiltCutoff[v];
            vFiltCutoff[v] => vFilt[v].freq;
        }
        for(0 => int i; i < NUM_SMP; i++) {
            if(smpConn[i] && !smpActive(i) && smpT[i] < now / second - 0.1) {
                smpPan[i].left =< masterL;
                smpPan[i].right =< masterR;
                smpLP[i] =< rvSend;
                0 => smpConn[i];
            }
            if(smpAmp[i] <= 0.0 || !smpDamp[i]) continue;
            smpAmp[i] * 0.72 => smpAmp[i];
            if(smpAmp[i] < 0.0005) 0.0 => smpAmp[i];
            thisSub => smpEnv[i].duration;
            smpAmp[i] => smpEnv[i].target;
        }

        masterGain + (masterTarget - masterGain) * 0.02 => masterGain;
        masterGain * volume => masterL.gain => masterR.gain;

        thisSub => now;
    }

    stepCount + 1 => stepCount;
}
