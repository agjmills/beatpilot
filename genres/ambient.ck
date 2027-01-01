// ambient.ck - Beatpilot Ambient Engine
// No drums. Evolving pads, warm drones, shimmering textures, all in space.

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
-99 => int REST;
6.2831853 => float TAU;

// ============ SAMPLE DETECTION ============
me.dir() + "/../samples/ambient/" => string smpDir;
0 => int useSamples;

// ============ CLOCK ============
70.0 => float BPM;
(60.0 / BPM / 4.0)::second => dur stepDur;
4 => int SUBSTEPS;
(60.0 / BPM / 4.0) / SUBSTEPS => float subDt; // seconds per substep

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
0 => int phraseStep;
0.0 => float tSec;

// ============ FX STATE (occasional tension/release) ============
0 => int fxType;  // 0=none, 1=hpf_sweep, 2=reverb_wash, 3=shimmer_swell
0 => int fxBar;
0 => int fxLen;
1.0 => float fxShimMul;

// ============ INTRO STATE (call to the dancefloor) ============
0 => int introActive;
0 => int introBar;
0 => int introLen;

// ============ LEAD LINE (64 steps = 4 bars of 16 steps) ============
int arpLine[64];
0 => int peakStep;
0 => int cellOpen;
0 => int keyOff;      // temporary modulation of the form
0 => int pedalMode;   // 0 = sub follows the chord root, 1 = tonic pedal, 2 = fifth pedal
0 => int colourOn;
0 => int formPass;
0 => int pendEnergy;
0 => int pendFlag;
-1 => int leadRep;   // which statement of the motif the current block is; -1 = lead not playing
0 => int leadBlocks; // lead blocks started so far in this 16-bar pass

// ============ ARRANGEMENT MASK (16 bars) ============
// 0=drone only, 1=drone+sub, 2=+pad, 3=+shimmer+lead
int arrangement[16];

// ============ HARMONY ============
// Chords and melody degrees live in a 7-note scale; the pentatonics use their parent mode.
[[0,2,4,5,7,9,11],   // 0: major (pentatonic major melody)
 [0,2,3,5,7,9,10],   // 1: dorian (pentatonic minor melody)
 [0,2,3,5,7,8,11],   // 2: harmonic minor
 [0,1,3,5,7,8,10],   // 3: phrygian
 [0,2,3,5,7,8,10],   // 4: natural minor
 [0,2,4,5,7,9,11]]   // 5: major
    @=> int harm[][];
[[0, 5], [1, 4], [2, 4], [3, 2]] @=> int scalePool[][];

// Chord roots as degrees of the 7-note scale; the chords actually used are filtered per scale
[[0, 3, 4, 5], [0, 5, 3, 4], [0, 4, 5, 3], [0, 3, 5, 4], [0, 5, 4, 3],
 [0, 2, 5, 4], [0, 4, 5, 2], [0, 5, 1, 4], [0, 4, 1, 5], [0, 2, 1, 4],
 [0, 2, 3, 6], [0, 6, 3, 4], [0, 4, 6, 3], [0, 3, 4, 6], [0, 6, 4, 2],
 [0, 5, 6, 3], [0, 1, 6, 5], [0, 5, 2, 3], [0, 3, 2, 5], [0, 5, 4, 1]]
    @=> int progs[][];
0 => int progIdx;
0 => int chordIdx;
0 => int chordRoot;
0 => int phraseBar;
0 => int phraseRepeat;
int chordSub[4];
int chordLen[4];
int chordBegin[4];
0 => int mood;  // 0=warm, 1=dark

fun float jitter(int n) {
    (n * 1103515245 + 12345) & 0x7fffffff => int h;
    return ((h >> 8) % 1001 - 500) / 10000.0;
}

fun int floorDiv(int a, int b) {
    a / b => int q;
    if((a % b != 0) && ((a < 0) != (b < 0))) q - 1 => q;
    return q;
}

fun int floorMod(int a, int b) {
    return a - floorDiv(a, b) * b;
}

fun int note(int degree, int octave) {
    harm[scaleType] @=> int scl[];
    floorDiv(degree, 7) => int oct;
    floorMod(degree, 7) => int d;
    return key + keyOff + octave * 12 + scl[d] + oct * 12;
}

fun int triadOk(int root) {
    note(root, 0) => int r;
    note(root + 2, 0) - r => int third;
    note(root + 4, 0) - r => int fifth;
    return (third == 3 || third == 4) && fifth == 7;
}

fun int rootOk(int root) {
    floorMod(root, 7) => int d;
    if(scaleType == 0 && (d == 3 || d == 6)) return 0;
    if(scaleType == 1 && (d == 1 || d == 5)) return 0;
    return 1;
}

fun int chordOk(int root) {
    return triadOk(root) && rootOk(root);
}

fun int progOk(int p) {
    for(0 => int i; i < 4; i++) if(!chordOk(progs[p][i])) return 0;
    return 1;
}

fun void voiceLead(int v[], int root, int lo, int hi) {
    int pc[3];
    for(0 => int i; i < 3; i++) note(root + 2 * i, 0) % 12 => pc[i];
    1000000.0 => float best;
    int bv[3];
    for(lo => int a; a <= hi; a++) {
        for(a + 1 => int b; b <= hi; b++) {
            for(b + 1 => int c; c <= hi; c++) {
                a % 12 => int x; b % 12 => int y; c % 12 => int z;
                if(x == y || y == z || x == z) continue;
                0 => int hit;
                for(0 => int i; i < 3; i++) if(pc[i] == x || pc[i] == y || pc[i] == z) hit++;
                if(hit < 3) continue;
                if(c - a > 14) continue;
                Math.abs(a - v[0]) + Math.abs(b - v[1]) + Math.abs(c - v[2]) => float cost;
                cost + Math.fabs((a + b + c) / 3.0 - 61.0) * 0.7 => cost;
                if(cost < best) { cost => best; a => bv[0]; b => bv[1]; c => bv[2]; }
            }
        }
    }
    for(0 => int i; i < 3; i++) bv[i] => v[i];
}

// ============ MASTER BUS ============
Gain masterL => HPF fxHPFL => DelayL wowL => Dyno limL => dac.left;
Gain masterR => HPF fxHPFR => DelayL wowR => Dyno limR => dac.right;
0.03::second => wowL.max => wowR.max;
0.008::second => wowL.delay => wowR.delay;
20.0 => fxHPFL.freq; 0.5 => fxHPFL.Q;
20.0 => fxHPFR.freq; 0.5 => fxHPFR.Q;
limL.limit(); 0.7 => limL.thresh; 5::ms => limL.attackTime; 100::ms => limL.releaseTime;
limR.limit(); 0.7 => limR.thresh; 5::ms => limR.attackTime; 100::ms => limR.releaseTime;
Gain voiceL => masterL;
Gain voiceR => masterR;
20.0 => float hpfTarget;
20.0 => float hpfCur;

fun void setHPF(float f) {
    f => fxHPFL.freq;
    f => fxHPFR.freq;
}

fun void hpfGlide() {
    while(true) {
        hpfCur + (hpfTarget - hpfCur) * 0.0247 => hpfCur;
        setHPF(hpfCur);
        1::ms => now;
    }
}
spork ~ hpfGlide();

// Tape wow and flutter: a slowly modulated master delay, decorrelated per channel
fun void tapeWow() {
    while(true) {
        now / second => float t;
        (0.008 + 0.0005 * Math.sin(TAU * t / 1.7) + 0.00025 * Math.sin(TAU * t / 5.3 + 1.0)
               + 0.00003 * Math.sin(TAU * t / 0.14))::second => wowL.delay;
        (0.008 + 0.0005 * Math.sin(TAU * t / 1.9 + 2.0) + 0.00025 * Math.sin(TAU * t / 4.7)
               + 0.00003 * Math.sin(TAU * t / 0.16 + 1.0))::second => wowR.delay;
        5::ms => now;
    }
}
spork ~ tapeWow();

// Tape hiss and air
Noise hissNL => HPF hissHL => Gain hissGL => masterL;
Noise hissNR => HPF hissHR => Gain hissGR => masterR;
5000.0 => hissHL.freq; 5000.0 => hissHR.freq;
0.0 => hissGL.gain; 0.0 => hissGR.gain;
0.007 => float hissLv;
0.0 => float mgHiss;

fun float sm(float cur, float tgt, float tau) {
    return cur + (tgt - cur) * (1.0 - Math.exp(-subDt / tau));
}

// ============ REVERB ============
// Four-line feedback network (Householder mix), damped in the loop, wet tapped at the
// delay outputs: lines 1 and 3 feed the left channel, 2 and 4 the right.
Gain rvSend => HPF rvHP => Gain rvPre;
220.0 => rvHP.freq; 0.7 => rvHP.Q;
DelayL rvD[4]; LPF rvLP[4]; Gain rvG[4]; Gain rvIn[4]; Gain rvC[16];
Gain rvOutL => masterL;
Gain rvOutR => masterR;
[0.0966, 0.1227, 0.1505, 0.1885] @=> float rvBase[];
[2800.0, 2600.0, 2400.0, 2200.0] @=> float rvCut[];
for(0 => int i; i < 4; i++) {
    rvPre => rvIn[i] => rvD[i];
    0.3::second => rvD[i].max;
    rvBase[i]::second => rvD[i].delay;
    rvD[i] => rvLP[i] => rvG[i];
    rvCut[i] => rvLP[i].freq; 0.5 => rvLP[i].Q;
    for(0 => int j; j < 4; j++) {
        rvG[i] => rvC[i * 4 + j] => rvIn[j];
        if(i == j) 0.5 => rvC[i * 4 + j].gain; else -0.5 => rvC[i * 4 + j].gain;
    }
}
rvD[0] => rvOutL; rvD[2] => rvOutL;
rvD[1] => rvOutR; rvD[3] => rvOutR;
0.78 => float rvFbBase;
0.34 => float rvWetBase;
rvFbBase => float rvFbT; rvFbBase => float rvFbC;
rvWetBase => float rvWetT; rvWetBase => float rvWetC;
for(0 => int i; i < 4; i++) rvFbC => rvG[i].gain;
rvWetC => rvOutL.gain; rvWetC => rvOutR.gain;

fun void rvModulate() {
    while(true) {
        now / second => float t;
        for(0 => int i; i < 4; i++)
            (rvBase[i] + 0.0006 * Math.sin(TAU * t / (11.0 + 4.7 * i) + i))::second => rvD[i].delay;
        10::ms => now;
    }
}
spork ~ rvModulate();

// ============ SAMPLE BUFFERS (textural percussion) ============
SndBuf smpTriangle => Gain smpTriangleG => Pan2 smpTriangleP;
SndBuf smpBelltree => Gain smpBelltreeG => Pan2 smpBelltreeP;
SndBuf smpSizzle => Gain smpSizzleG => Pan2 smpSizzleP;
SndBuf smpShaker => Gain smpShakerG => Pan2 smpShakerP;
SndBuf smpWash => Gain smpWashG => Pan2 smpWashP;
SndBuf smpCabasa => Gain smpCabasaG => Pan2 smpCabasaP;
SndBuf smpBells => Gain smpBellsG => Pan2 smpBellsP;
-0.3 => smpTriangleP.pan; 0.3 => smpBelltreeP.pan;
0.4 => smpSizzleP.pan; -0.4 => smpShakerP.pan;
0.0 => smpWashP.pan; 0.35 => smpCabasaP.pan; -0.35 => smpBellsP.pan;
Gain smpSnd => rvSend;
0.6 => smpSnd.gain;
[smpTriangleP, smpBelltreeP, smpSizzleP, smpShakerP, smpWashP, smpCabasaP, smpBellsP] @=> Pan2 smpPans[];
for(0 => int i; i < 7; i++) { smpPans[i].left => voiceL; smpPans[i].right => voiceR; }
smpTriangleG => smpSnd; smpBelltreeG => smpSnd; smpSizzleG => smpSnd; smpShakerG => smpSnd;
smpWashG => smpSnd; smpCabasaG => smpSnd; smpBellsG => smpSnd;
0.0 => smpTriangleG.gain; 0.0 => smpBelltreeG.gain;
0.0 => smpSizzleG.gain; 0.0 => smpShakerG.gain;
0.0 => smpWashG.gain; 0.0 => smpCabasaG.gain; 0.0 => smpBellsG.gain;

FileIO smpTest;
if(smpTest.open(smpDir + "triangle.wav", FileIO.READ)) {
    smpTest.close();
    smpTriangle.read(smpDir + "triangle.wav");
    smpBelltree.read(smpDir + "belltree.wav");
    smpSizzle.read(smpDir + "sizzle.wav");
    smpShaker.read(smpDir + "shaker.wav");
    smpWash.read(smpDir + "cymbal_wash.wav");
    smpCabasa.read(smpDir + "cabasa.wav");
    smpBells.read(smpDir + "sleighbells.wav");
    smpTriangle.samples() => smpTriangle.pos;
    smpBelltree.samples() => smpBelltree.pos;
    smpSizzle.samples() => smpSizzle.pos;
    smpShaker.samples() => smpShaker.pos;
    smpWash.samples() => smpWash.pos;
    smpCabasa.samples() => smpCabasa.pos;
    smpBells.samples() => smpBells.pos;
    1 => useSamples;
    <<< "Beatpilot [ambient]: samples loaded" >>>;
} else {
    <<< "Beatpilot [ambient]: no samples found, using synthesis" >>>;
}

0.125 => float droneLv;
0.030 => float subLv;
0.50 => float padLv;
0.15 => float shimLv;
0.11 => float arpLv;
0.22 => float strLv;
0.028 => float texLv;

// ============ DRONE (layered: FM + warm TriOsc) ============
SinOsc droneMod => SinOsc droneCarr => LPF droneFilt => Gain droneG => Pan2 droneP;
2 => droneCarr.sync;
0.25 => droneCarr.gain;
20.0 => droneMod.gain;
300.0 => droneFilt.freq; 0.5 => droneFilt.Q;
0.0 => droneG.gain;
TriOsc droneWarm1 => LPF droneWF => droneG;
TriOsc droneWarm2 => droneWF;
0.15 => droneWarm1.gain; 0.15 => droneWarm2.gain;
400.0 => droneWF.freq; 0.6 => droneWF.Q;
droneP.left => voiceL; droneP.right => voiceR;
droneG => Gain droneSnd => rvSend;
0.2 => droneSnd.gain;
0.0 => float droneAmpTarget;
0.0 => float droneAmpCurrent;
20.0 => float droneModTarget;

// ============ SUB DRONE ============
TriOsc subDrone => LPF subFilt => Gain subG => Pan2 subP;
SinOsc subSin => subFilt;
0.6 => subSin.gain;
200.0 => subFilt.freq; 1.0 => subFilt.Q;
0.0 => subG.gain;
subP.left => voiceL; subP.right => voiceR;
0.0 => float subAmpTarget;
0.0 => float subAmpCurrent;

// ============ PAD (detuned tri pairs x3, two banks crossfaded at chord changes) ============
// a-sides feed the left filter, b-sides the right.
TriOsc padO[12]; Gain padBG[4];
LPF padFiltL => Gain padGL => Pan2 padPL;
LPF padFiltR => Gain padGR => Pan2 padPR;
for(0 => int bk; bk < 2; bk++) {
    for(0 => int sd; sd < 2; sd++) {
        if(sd == 0) padBG[bk * 2 + sd] => padFiltL; else padBG[bk * 2 + sd] => padFiltR;
        for(0 => int v; v < 3; v++) {
            padO[bk * 6 + v * 2 + sd] => padBG[bk * 2 + sd];
            if(v == 2) 0.12 => padO[bk * 6 + v * 2 + sd].gain; else 0.15 => padO[bk * 6 + v * 2 + sd].gain;
        }
    }
}
1.0 => padBG[0].gain; 1.0 => padBG[1].gain; 0.0 => padBG[2].gain; 0.0 => padBG[3].gain;
1000.0 => padFiltL.freq; 0.7 => padFiltL.Q;
1000.0 => padFiltR.freq; 0.7 => padFiltR.Q;
-0.4 => padPL.pan; 0.4 => padPR.pan;
0.0 => padGL.gain; 0.0 => padGR.gain;
padPL.left => voiceL; padPL.right => voiceR;
padPR.left => voiceL; padPR.right => voiceR;
padGL => Gain padSnd => rvSend; padGR => padSnd;
0.5 => padSnd.gain;
0.0 => float padAmpTarget;
0.0 => float padAmpCurrent;
1000.0 => float padFiltTarget;
0.0 => float padLfoPhase;
0.0 => float padBreathPhase;
[55, 59, 62] @=> int padV[];  // voice-led pad voices (MIDI), moved by voiceLead()
float padBase[6]; float padT[3];  // base freq per bank voice; target of the incoming chord
0 => int padBank;
1.0 => float padXf;               // crossfade progress to the current bank
float shimBank[6]; float shimT[3];
-99 => int voicedRoot;         // chordRoot the pad + shimmer are currently voiced for
0.0 => float droneT; 0.0 => float subT; // drone/sub glide targets (Hz)
0 => int arrLvl;               // effective arrangement level (mask + energy)

// ============ SHIMMER (chord cluster, not single tone) ============
SinOsc shimO[8]; Gain shimBG[4];
LPF shimFiltL => Gain shimGL => Pan2 shimPL;
LPF shimFiltR => Gain shimGR => Pan2 shimPR;
[0.2, 0.15, 0.15, 0.12] @=> float shimOG[];
for(0 => int bk; bk < 2; bk++) {
    for(0 => int sd; sd < 2; sd++) {
        if(sd == 0) shimBG[bk * 2 + sd] => shimFiltL; else shimBG[bk * 2 + sd] => shimFiltR;
        shimO[bk * 4 + sd * 2] => shimBG[bk * 2 + sd];
        shimO[bk * 4 + sd * 2 + 1] => shimBG[bk * 2 + sd];
        shimOG[sd * 2] => shimO[bk * 4 + sd * 2].gain;
        shimOG[sd * 2 + 1] => shimO[bk * 4 + sd * 2 + 1].gain;
    }
}
1.0 => shimBG[0].gain; 1.0 => shimBG[1].gain; 0.0 => shimBG[2].gain; 0.0 => shimBG[3].gain;
3000.0 => shimFiltL.freq; 0.5 => shimFiltL.Q;
3000.0 => shimFiltR.freq; 0.5 => shimFiltR.Q;
-0.35 => shimPL.pan; 0.35 => shimPR.pan;
0.0 => shimGL.gain; 0.0 => shimGR.gain;
shimPL.left => voiceL; shimPL.right => voiceR;
shimPR.left => voiceL; shimPR.right => voiceR;
shimGL => Gain shimSnd => rvSend; shimGR => shimSnd;
0.8 => shimSnd.gain;
0.0 => float shimAmpTarget;
0.0 => float shimAmpCurrent;

// ============ STRINGS (sparse, cinematic long tones) ============
TriOsc str1a => LPF strFiltL => Gain strGL => Pan2 strPL;
TriOsc str2a => strFiltL;
TriOsc str1b => LPF strFiltR => Gain strGR => Pan2 strPR;
TriOsc str2b => strFiltR;
0.15 => str1a.gain; 0.14 => str1b.gain;
0.12 => str2a.gain; 0.11 => str2b.gain;
1800.0 => strFiltL.freq; 0.6 => strFiltL.Q;
1800.0 => strFiltR.freq; 0.6 => strFiltR.Q;
-0.3 => strPL.pan; 0.3 => strPR.pan;
0.0 => strGL.gain; 0.0 => strGR.gain;
strPL.left => voiceL; strPL.right => voiceR;
strPR.left => voiceL; strPR.right => voiceR;
strGL => Gain strSnd => rvSend; strGR => strSnd;
0.7 => strSnd.gain;
0.0 => float strAmpTarget;
0.0 => float strAmpCurrent;
1800.0 => float strFiltTarget;
0.0 => float strF1; 0.0 => float strF2; 0.0 => float strT1; 0.0 => float strT2;

// ============ LEAD (bell notes: detuned sine pairs, ADSR per voice) ============
// Four round-robin voices so a ringing note is never re-pitched mid-sound.
Gain arpBus => LPF arpFilt => Gain arpG => Pan2 arpP;
SinOsc arpA[4]; SinOsc arpB[4]; ADSR arpEnv[4]; Gain arpPk[4];
for(0 => int i; i < 4; i++) {
    arpA[i] => arpEnv[i]; arpB[i] => arpEnv[i]; arpEnv[i] => arpPk[i] => arpBus;
    0.5 => arpA[i].gain; 0.5 => arpB[i].gain; 0.0 => arpPk[i].gain;
    arpEnv[i].set(14::ms, 2800::ms, 0.0, 300::ms);
}
0 => int arpVoice;
2400.0 => arpFilt.freq; 0.6 => arpFilt.Q;
0.0 => arpG.gain;
arpP.left => voiceL; arpP.right => voiceR;
arpG => Gain arpSnd => rvSend;
0.5 => arpSnd.gain;
// Dotted-quarter ping-pong delay: wet tapped at the delay outputs, outside the feedback path
DelayL leadDlyA; DelayL leadDlyB; LPF leadLPA; LPF leadLPB;
Gain leadFbA; Gain leadFbB; Gain leadOutA; Gain leadOutB;
Pan2 leadPA; Pan2 leadPB;
arpG => leadDlyA => leadLPA => leadFbA => leadDlyB => leadLPB => leadFbB => leadDlyA;
leadDlyA => leadOutA => leadPA;
leadDlyB => leadOutB => leadPB;
(60.0 / BPM * 0.75)::second => leadDlyA.max => leadDlyA.delay;
(60.0 / BPM * 0.75)::second => leadDlyB.max => leadDlyB.delay;
1800.0 => leadLPA.freq; 1800.0 => leadLPB.freq;
0.55 => leadFbA.gain; 0.55 => leadFbB.gain;
0.45 => leadOutA.gain; 0.45 => leadOutB.gain;
-0.6 => leadPA.pan; 0.6 => leadPB.pan;
leadPA.left => voiceL; leadPA.right => voiceR;
leadPB.left => voiceL; leadPB.right => voiceR;
0.0 => float arpAmpTarget;
0.0 => float arpAmpCurrent;
5 => int melOct;   // melody octave, chosen per chord to keep it in ~C4-C6
REST => int lastStrNote;
REST => int lastMelNote;
-1 => int lastDropBar;

// ============ TEXTURE (filtered noise breath, decorrelated L/R) ============
Noise texNL => BPF texBPL => Gain texGL => voiceL;
Noise texNR => BPF texBPR => Gain texGR => voiceR;
800.0 => texBPL.freq; 3.0 => texBPL.Q;
800.0 => texBPR.freq; 3.0 => texBPR.Q;
0.0 => texGL.gain; 0.0 => texGR.gain;
0.0 => float texAmpTarget;
0.0 => float texAmpCurrent;
800.0 => float texBPT;

// ============ PING BELLS (own 43-step loop, so alignments with the 64-step motif recur rarely) ============
SinOsc pngA[2]; SinOsc pngB[2]; ADSR pngEnv[2]; Gain pngPk[2];
Gain pngBus => LPF pngFilt => Gain pngG => Pan2 pngP;
2800.0 => pngFilt.freq; 0.5 => pngFilt.Q;
for(0 => int i; i < 2; i++) {
    pngA[i] => pngEnv[i]; pngB[i] => pngEnv[i]; pngEnv[i] => pngPk[i] => pngBus;
    0.5 => pngA[i].gain; 0.5 => pngB[i].gain; 0.0 => pngPk[i].gain;
    pngEnv[i].set(20::ms, 4200::ms, 0.0, 300::ms);
}
0.0 => pngG.gain;
pngP.left => voiceL; pngP.right => voiceR;
pngG => Gain pngSnd => rvSend;
0.7 => pngSnd.gain;
0.08 => float pngLv;
0.0 => float pngAmpTarget;
0.0 => float pngAmpCurrent;
0 => int pngVoice;

// ============ GENERATE ARRANGEMENT ============
// A six-pass form (statement, development, fuller in a new key, breakdown, return, outro) that
// advances only while events arrive; the cell is the same throughout.
fun void generateArrangement() {
    [[1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 2, 2, 2, 2],   // 0 statement
     [1, 1, 1, 1, 3, 3, 3, 3, 2, 2, 2, 2, 3, 3, 3, 3],   // 1 development
     [3, 3, 3, 3, 3, 3, 3, 3, 2, 2, 2, 2, 3, 3, 3, 3],   // 2 fuller, key up a fourth
     [0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2],   // 3 breakdown, builds into the return
     [3, 3, 3, 3, 3, 3, 3, 3, 2, 2, 2, 2, 3, 3, 3, 3],   // 4 return
     [2, 2, 2, 2, 1, 1, 1, 1, 0, 0, 0, 0, 1, 1, 1, 1]]   // 5 outro
        @=> int tpl[][];
    [[6, 2, 6, 2], [8, 4, 2, 2], [4, 6, 2, 4], [2, 6, 4, 4], [4, 4, 4, 4]] @=> int lens[][];
    phraseRepeat % 6 => formPass;
    -1 => int li;
    if(formPass == 0 || formPass == 4) 4 => li;
    else if(formPass == 3) 1 => li;
    else if(formPass == 5) 0 => li;
    else (seed / 7 + formPass) % 4 => li;
    for(0 => int i; i < 16; i++) tpl[formPass][i] => arrangement[i];
    0 => int acc;
    for(0 => int i; i < 4; i++) {
        lens[li][i] => chordLen[i];
        acc => chordBegin[i];
        lens[li][i] +=> acc;
    }
    0 => keyOff;
    if(formPass == 2) 5 => keyOff;
    0 => pedalMode;
    if(formPass == 1 || formPass == 5) 1 => pedalMode;
    if(formPass == 3) 2 => pedalMode;
    if(formPass == 0) 0 => colourOn; else 1 => colourOn;
}

fun int snapDeg(int d) {
    floorMod(d, 7) => int r;
    if(r == 1 || r == 3 || r == 5) return d - 1;
    if(r == 6) return d + 1;
    return d;
}

// ============ GENERATE LEAD LINE ============
// Cell-based 4-bar phrase, stored as scale degrees relative to chordRoot so it follows the
// harmony. Wide ambient spacing.
fun void generateArp() {
    for(0 => int i; i < 64; i++) REST => arpLine[i];
    [0, 2, 4, 2] @=> int startPool[];
    [1, 2, -1, 2, 1, -2] @=> int leapPool[];
    [-1, 0, 1, -1, 0] @=> int resPool[];
    [[0, 6, 10], [0, 4, 10], [2, 8, 12], [0, 8, 12]] @=> int rhy[][];
    startPool[seed % 4] => int c0;
    leapPool[(seed / 5) % 6] => int leap1;
    resPool[(seed / 31) % 5] => int resolve;
    c0 + leap1 => int c1;
    c1 + resolve => int c2;
    rhy[(seed / 3) % 4] @=> int r[];
    // strong-beat notes snap to chord tones when played, so the cell must stay three distinct
    // pitches after snapping or the variations are inaudible
    for(0 => int k; k < 8; k++) {
        c0 => int e0; c1 => int e1; c2 => int e2;
        if(r[0] % 8 == 0) snapDeg(c0) => e0;
        if(r[1] % 8 == 0) snapDeg(c1) => e1;
        if(r[2] % 8 == 0) snapDeg(c2) => e2;
        if(e0 != e1 && e1 != e2 && e0 != e2) break;
        if(e0 == e1) c1 + 1 => c1; else c2 + 1 => c2;
    }
    (seed / 11) % 3 => int varType;
    // Bar 1: statement
    c0 => arpLine[r[0]]; c1 => arpLine[r[1]]; c2 => arpLine[r[2]];
    // Bar 2: variation (up a 3rd / inverted / retrograde)
    if(varType == 0) {
        c0 + 2 => arpLine[16 + r[0]]; c1 + 2 => arpLine[16 + r[1]]; c2 + 2 => arpLine[16 + r[2]];
    } else if(varType == 1) {
        c0 => arpLine[16 + r[0]]; c0 - leap1 => arpLine[16 + r[1]]; c0 - leap1 - resolve => arpLine[16 + r[2]];
    } else {
        c2 => arpLine[16 + r[0]]; c1 => arpLine[16 + r[1]]; c0 => arpLine[16 + r[2]];
    }
    // Bar 3: cell higher, then an approach note into bar 4 (from above when the cell has climbed)
    c0 + 2 => arpLine[32 + r[0]]; c1 + 2 => arpLine[32 + r[1]]; c2 + 2 => arpLine[32 + r[2]];
    if(c2 + 2 > c0 + 3) c0 + 1 => arpLine[32 + 14]; else c0 - 1 => arpLine[32 + 14];
    32 + r[0] => peakStep;
    if(arpLine[32 + r[1]] > arpLine[peakStep]) 32 + r[1] => peakStep;
    if(arpLine[32 + r[2]] > arpLine[peakStep]) 32 + r[2] => peakStep;
    // Bar 4: half the cell, resolve to the chord root nearest the cell's last note
    c0 => arpLine[48]; c1 => arpLine[48 + r[1]]; floorDiv(c1 + 3, 7) * 7 => arpLine[48 + 12];
    c0 => cellOpen;
}

// Effective arrangement level: the mask, shaped by energy
// (energy 1 = no melody, energy 3 = one layer richer, energy 0 = drone + sub)
fun int effLevel(int bar) {
    if(bar < 0 || bar > 15) return 0;
    arrangement[bar] => int lv;
    if(energy >= 3) lv + 1 => lv;
    if(energy == 1 && lv > 2) 2 => lv;
    if(energy == 0 && lv > 1) 1 => lv;
    if(lv > 3) 3 => lv;
    return lv;
}

fun int clashes(int midi) {
    for(0 => int i; i < 3; i++) {
        note(chordRoot + 2 * i, 0) % 12 => int pc;
        if(((midi - pc) % 12 + 12) % 12 == 0) return 0;
    }
    for(0 => int i; i < 3; i++) {
        note(chordRoot + 2 * i, 0) % 12 => int pc;
        ((midi - pc) % 12 + 12) % 12 => int d;
        if(d == 1 || d == 11 || d == 6) return 1;
    }
    return 0;
}

// Weak-beat melody degree: the cell's own note if it is playable, else a neighbour; repeats of
// the previous pitch are avoided while an alternative exists
fun int weakFit(int dg, int oct) {
    [dg, dg - 1, dg + 1] @=> int cand[];
    -1 => int pick;
    for(0 => int pass; pass < 2 && pick < 0; pass++) {
        for(0 => int i; i < 3 && pick < 0; i++) {
            floorMod(chordRoot + cand[i], 7) => int ad;
            if(scaleType == 0 && (ad == 3 || ad == 6)) continue;
            if(scaleType == 1 && (ad == 1 || ad == 5)) continue;
            note(chordRoot + cand[i], oct) => int m;
            if(clashes(m)) continue;
            if(pass == 0 && m == lastMelNote) continue;
            i => pick;
        }
    }
    if(pick < 0) return snapDeg(dg);
    return cand[pick];
}

// Upper colour tone of the shimmer stack: the 9th or the 11th when neither is a semitone from a
// chord tone, else the plain fifth above the pad
fun float colourFreq() {
    if(colourOn) {
        [8, 10] @=> int cands[];
        for(0 => int k; k < 2; k++) {
            cands[(chordIdx + k) % 2] => int d;
            note(chordRoot + d, 5) => int pit;
            1 => int clear;
            for(0 => int i; i < 3; i++) {
                ((pit - note(chordRoot + 2 * i, 0)) % 12 + 12) % 12 => int iv;
                if(iv == 1 || iv == 11) 0 => clear;
            }
            if(clear) return Std.mtof(pit);
        }
    }
    return Std.mtof(padV[2] + 12);
}

// Re-voice pad + shimmer for the current chord (voice-led), drone/sub targets
fun void voiceChord() {
    if(chordRoot == voicedRoot) return;
    chordRoot => voicedRoot;
    voiceLead(padV, chordRoot, 48, 78);
    for(0 => int i; i < 3; i++) {
        Std.mtof(padV[i]) => padT[i];
        Std.mtof(padV[i] + 12) => shimT[i];
    }
    colourFreq() => shimT[2];
    if(padBase[0] < 1.0) {
        for(0 => int i; i < 3; i++) { padT[i] => padBase[i]; padT[i] => padBase[3 + i]; shimT[i] => shimBank[i]; shimT[i] => shimBank[3 + i]; }
        1.0 => padXf;
    } else {
        1 - padBank => padBank;
        for(0 => int i; i < 3; i++) padT[i] => padBase[padBank * 3 + i];
        0.0 => padXf;
        for(0 => int i; i < 3; i++) shimT[i] => shimBank[padBank * 3 + i];
    }
    chordRoot => int pedalRoot;
    if(pedalMode == 1) 0 => pedalRoot;
    if(pedalMode == 2) 4 => pedalRoot;
    29 + floorMod(note(pedalRoot, 0) - 29, 12) => int subMidi;
    Std.mtof(subMidi + 12) => droneT;
    Std.mtof(subMidi) => subT;
    if(droneCarr.freq() < 21.0 || masterGain < 0.001) {
        droneT => droneCarr.freq; subT => subDrone.freq; subT => subSin.freq;
    }
    // melody octave: the one that puts the cell's opening note nearest the last pitch played
    72 => int tgt;
    if(lastMelNote != REST) lastMelNote => tgt;
    1000 => int bestD;
    for(4 => int o; o <= 6; o++) {
        note(chordRoot + cellOpen, o) => int pit;
        if(pit < 58 || pit > 74) continue;
        Math.abs(pit - tgt) => int dd;
        if(dd < bestD) { dd => bestD; o => melOct; }
    }
    // Sustaining strings follow the pad's voice-leading instead of hanging over
    if(strAmpCurrent > 0.001) { Std.mtof(padV[1]) => strT1; Std.mtof(padV[2]) => strT2; }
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
            newSeed % 256 => seed;
            scalePool[floorMod(newScale, 4)][(seed / 9) % 2] => scaleType;
            if(scaleType >= 2 && scaleType <= 4) 1 => mood; else 0 => mood;
            int cand[progs.cap()];
            0 => int nc;
            for(0 => int p; p < progs.cap(); p++) if(progOk(p)) { p => cand[nc]; nc++; }
            cand[((seed / 6) + (seed / 40)) % nc] => progIdx;
            -1 => phraseBar; // the advance below lands it on bar 0
            0 => chordIdx;
            0 => phraseStep;
            0 => phraseRepeat;
            0 => leadBlocks;
            -1 => leadRep;
            for(0 => int ci; ci < 4; ci++) -1 => chordSub[ci];
            progs[progIdx][0] => chordRoot;

            generateArp();
            generateArrangement();
            -99 => voicedRoot; // new key/scale: re-voice even if the root degree is unchanged
            voiceChord();
        }

        if(newTs != lastEventTs && newTs > 0) {
            newTs => lastEventTs;

            newEnergy => int ne;
            if(ne > 3) 3 => ne;
            if(ne < 0) 0 => ne;
            0 => barsSinceEvent;
            if(masterTarget < 0.01) {
                // returning from silence: the form starts again at its statement
                ne => energy;
                0 => pendFlag;
                -1 => phraseBar;
                0 => phraseStep;
                0 => phraseRepeat;
                0 => leadBlocks;
                -1 => leadRep;
                for(0 => int ci; ci < 4; ci++) -1 => chordSub[ci];
                generateArrangement();
                -99 => voicedRoot;
            } else {
                // energy changes wait for the next 4-bar boundary
                ne => pendEnergy;
                1 => pendFlag;
            }

            // Coming back from silence? Ethereal ambient intro
            if(masterTarget < 0.01 && newEnergy >= 2) {
                if((seed + newSeed) % 2 == 0) {
                    1 => introActive;
                    0 => introBar;
                    4 => introLen; // ambient always gets 4-bar intro
                    400.0 => hpfTarget => hpfCur;
                    setHPF(400.0);
                }
            }

            1.0 => masterTarget;

            // Drone always on — pitch glides to the chord root (substep loop)
            droneLv => droneAmpTarget;
            voiceChord();

            // Arrangement mask gates initial layer targets
            effLevel(phraseBar) => int initArr;
            if(phraseBar < 0) effLevel(0) => initArr;
            if(initArr >= 1) subLv => subAmpTarget; else 0.0 => subAmpTarget;
            if(initArr >= 2) {
                padLv * 0.5 => padAmpTarget;
                texLv => texAmpTarget;
            } else {
                0.0 => padAmpTarget;
                0.0 => texAmpTarget;
            }
            if(initArr >= 3) {
                shimLv => shimAmpTarget;
                arpLv => arpAmpTarget;
            } else {
                0.0 => shimAmpTarget;
                0.0 => arpAmpTarget;
            }
        }
    }
}

// ============ NOW PLAYING (read by the Claude Code mod) ============
fun void writeNow() {
    if(nowPath == "") return;
    FileIO nf;
    if(!nf.open(nowPath, FileIO.WRITE)) return;
    "" => string sc;
    for(0 => int i; i < 7; i++) {
        if(i > 0) "," +=> sc;
        harm[scaleType][i] + "" +=> sc;
    }
    "" => string pr;
    for(0 => int i; i < progs[progIdx].cap(); i++) {
        if(i > 0) "," +=> pr;
        progs[progIdx][i] + "" +=> pr;
    }
    effLevel(phraseBar) => int lvl;
    0 => int on;
    if(masterTarget > 0.01) 1 => on;
    "" => string ar;
    for(0 => int i; i < 16; i++) {
        if(i > 0) "," +=> ar;
        arrangement[i] + "" +=> ar;
    }
    nf.write("genre ambient\n");
    nf.write("bpm " + (BPM $ int) + "\n");
    nf.write("tick " + stepCount + "\n");
    nf.write("energy " + energy + "\n");
    nf.write("key " + ((key + keyOff) % 12) + "\n");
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

// ============ MAIN LOOP ============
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

        // Advance chord progression: change every 4 bars
        phraseBar + 1 => phraseBar;
        if(phraseBar >= 16) {
            0 => phraseBar;
            if(masterTarget > 0.01) phraseRepeat + 1 => phraseRepeat;
            for(0 => int ci; ci < 4; ci++) -1 => chordSub[ci];
            if(phraseRepeat % 3 == 2 && energy >= 2) {
                // Deceptive resolution: up 5 degrees, skipped unless it is a real chord
                (seed * 13 + phraseRepeat) % 4 => int subIdx;
                (progs[progIdx][subIdx] + 5) % 7 => int subRoot;
                if(chordOk(subRoot)) subRoot => chordSub[subIdx];
            }
            generateArrangement();
            -99 => voicedRoot;
        }
        if(phraseBar == 0) 0 => leadBlocks;
        -1 => lastDropBar;
        0 => chordIdx;
        for(0 => int ci; ci < 4; ci++) if(phraseBar >= chordBegin[ci]) ci => chordIdx;
        progs[progIdx][chordIdx] => chordRoot;
        if(chordSub[chordIdx] >= 0) chordSub[chordIdx] => chordRoot;

        // ---- ARRANGEMENT GATING: control which layers are active ----
        if(pendFlag && phraseBar % 4 == 0) { pendEnergy => energy; 0 => pendFlag; }
        effLevel(phraseBar) => arrLvl;
        arrLvl => int arrLevel;
        voiceChord();
        // Which statement of the motif this 4-bar block plays, counted from the lead's entry
        if(phraseBar % 4 == 0) {
            if(arrLevel >= 3) {
                leadBlocks => leadRep;
                leadBlocks + 1 => leadBlocks;
                if(leadRep > 3) 3 => leadRep;
            } else -1 => leadRep;
        }
        (phraseBar - chordBegin[chordIdx]) * 4 / chordLen[chordIdx] => int chordBar;

        // Sub: arrangement >= 1
        if(arrLevel >= 1) subLv => subAmpTarget; else 0.0 => subAmpTarget;
        // Pad: arrangement >= 2, dynamics follow the chord's four bars
        if(arrLevel >= 2) {
            [1.0, 1.0, 2.0, 0.7] @=> float padArc[];
            padLv * 0.5 * padArc[chordBar] => padAmpTarget;
            if(energy >= 3) padAmpTarget * 1.3 => padAmpTarget;
            [700.0, 1000.0, 1500.0, 2100.0] @=> float padOpen[];
            padOpen[chordBar] => padFiltTarget;
            if(mood == 1) padFiltTarget * 0.8 => padFiltTarget;
            texLv => texAmpTarget;
        } else {
            0.0 => padAmpTarget;
            0.0 => texAmpTarget;
        }
        if(arrLevel >= 2) pngLv => pngAmpTarget; else 0.0 => pngAmpTarget;
        // Shimmer + lead: arrangement >= 3
        if(arrLevel >= 3) {
            shimLv * fxShimMul => shimAmpTarget;
            arpLv => arpAmpTarget;
        } else {
            0.0 => shimAmpTarget;
            0.0 => arpAmpTarget;
        }

        // Energy decay
        if(barsSinceEvent > 10 && energy > 0 && phraseBar % 4 == 0) {
            energy - 1 => energy;
            0 => barsSinceEvent;
        }

        // Fade out when idle — no auto-evolution, just graceful silence
        if(barsSinceEvent > 12 && energy == 0) {
            0.0 => masterTarget;
        }

        // ---- INTRO: ethereal fade-in ----
        if(introActive) {
            introBar + 1 => introBar;
            if(introBar > introLen) {
                // Resolve — full sound opens
                0 => introActive;
                rvWetBase => rvWetT => rvWetC;
                rvFbBase => rvFbT => rvFbC;
            } else {
                introBar $ float / introLen $ float => float p;
                rvWetBase * 1.5 => rvWetT;
                rvFbBase + 0.03 => rvFbT;
                if(arrLevel < 3) shimLv * (1.6 + 0.6 * p) => shimAmpTarget;
            }
        }

        // ---- FX: occasional tension/release ----
        if(fxType == 0 && energy >= 2 && phraseBar == 12 && !introActive && formPass == 3) {
            (phraseRepeat / 6) % 2 + 1 => int bt;
            if(bt == 2) 3 => fxType; else 1 => fxType;
            0 => fxBar;
            4 => fxLen;
        }
        if(fxType == 0 && energy >= 2 && phraseBar == 12 && !introActive && formPass != 3) {
            (seed * 7 + stepCount / 320) % 5 => int fxRoll;
            if(fxRoll <= 1) {
                ((seed / 5) + stepCount / 320) % 3 + 1 => fxType;
                0 => fxBar;
                4 => fxLen;
            }
        }
        if(fxType > 0) {
            fxBar + 1 => fxBar;
            if(fxBar > fxLen) {
                0 => fxType; 0 => fxBar;
                1.0 => fxShimMul;
            } else {
                fxBar $ float / fxLen $ float => float p;
                if(fxType == 2) {
                    rvWetBase * (1.0 + p * 0.3) => rvWetT;
                    rvFbBase + p * 0.03 => rvFbT;
                } else if(fxType == 3) {
                    1.0 + p * 1.3 => fxShimMul;
                    if(arrLevel >= 3) shimLv * fxShimMul => shimAmpTarget;
                }
            }
        }
        if(fxType == 0 && !introActive) {
            rvWetBase => rvWetT;
            rvFbBase => rvFbT;
        }
    }

    // ---- LEAD: cell phrase (relative to chordRoot), round-robin bell voices ----
    arpLine[phraseStep] => int rel;
    phraseStep / 16 => int mBar;
    0 => int shortNote;
    if(leadRep >= 0 && arrLvl >= 3) {
        if(rel == REST && leadRep == 3 && phraseStep % 16 == 14 && phraseStep + 2 < 64 &&
           arpLine[phraseStep + 2] != REST && (seed / 3 + phraseRepeat + mBar) % 2 == 0) {
            arpLine[phraseStep + 2] - 1 => rel;
            1 => shortNote;
        }
        if(rel != REST) {
            1 => int play;
            if(leadRep == 1 && mBar > 0 && phraseStep != 60 && lastDropBar != phraseBar &&
               (seed + phraseStep + phraseRepeat * 3) % 5 == 0) { 0 => play; phraseBar => lastDropBar; }
            if(play) {
                melOct => int oct;
                rel => int dg;
                if(!shortNote) {
                    if(phraseStep % 8 == 0) {
                        snapDeg(dg) => dg;
                    } else {
                        weakFit(dg, oct) => dg;
                    }
                }
                note(chordRoot + dg, oct) => int mn;
                if(leadRep == 2 && phraseStep == peakStep && mn + 12 <= 86) mn + 12 => mn;
                mn => lastMelNote;
                Std.mtof(mn) => float f;
                arpVoice => int v;
                (arpVoice + 1) % 4 => arpVoice;
                f * 0.998 => arpA[v].freq; f * 1.002 => arpB[v].freq;
                // contour: bar 3 peaks, bar 4 pulls back
                [0.8, 0.85, 1.0, 0.7] @=> float cont[];
                cont[mBar] + jitter(seed * 7919 + stepCount * 31 + 1) => arpPk[v].gain;
                floorMod(dg, 7) => int rd;
                2800 => int decay;
                if(rd != 0 && rd != 2 && rd != 4) 1200 => decay;
                if(shortNote) 900 => decay;
                arpEnv[v].set(14::ms, decay::ms, 0.0, 300::ms);
                arpEnv[v].keyOn();
                // Strings: shadow a chord-tone melody note with a bowed 3rd-dyad,
                // once in bars 1 and 3 of the phrase
                if((rd == 0 || rd == 2 || rd == 4) && (mBar == 0 || mBar == 2) && phraseBar != lastStrNote) {
                    phraseBar => lastStrNote; // one bowed dyad per bar
                    Std.mtof(note(chordRoot + dg, oct - 1)) => float f1;
                    2 => int up; if(rd == 4) 3 => up; // 5th -> root above, never the 7th
                    Std.mtof(note(chordRoot + dg + up, oct - 1)) => float f2;
                    f1 => strT1; f2 => strT2;
                    if(str1a.freq() < 21.0 || strAmpCurrent < 0.001) { f1 => strF1; f2 => strF2; }
                    strLv => strAmpTarget;
                    2200.0 + Math.random2f(0.0, 600.0) => strFiltTarget;
                }
            }
        }
    }
    if(arrLvl < 3) 0.0 => strAmpTarget;

    // ---- TEXTURE: noise breath, gated by arrangement ----
    if(arrLvl >= 2 && stepCount % 53 == 0) {
        300.0 + Math.random2f(0.0, 600.0) => texBPT;
        texLv * 1.3 => texAmpTarget;
    }

    // ---- PING BELLS: own 43-step loop, chord tones in the octave above the lead ----
    stepCount % 43 => int pl;
    if(arrLvl >= 2 && (pl == 0 || pl == 19 || pl == 31)) {
        [0, 2, 4] @=> int pdeg[];
        note(chordRoot + pdeg[(seed + stepCount / 43 + pl) % 3], 6) => int pm;
        while(pm > 88) pm - 12 => pm;
        pngVoice => int pv;
        1 - pngVoice => pngVoice;
        Std.mtof(pm) * 0.998 => pngA[pv].freq; Std.mtof(pm) * 1.002 => pngB[pv].freq;
        0.6 + jitter(seed * 7919 + stepCount * 31 + 3) => pngPk[pv].gain;
        [-0.5, 0.0, 0.5] @=> float ppan[];
        ppan[(stepCount / 43) % 3] => pngP.pan;
        pngEnv[pv].keyOn();
    }

    // ---- SAMPLE TEXTURES: independent prime-length loops, plus swells into chord changes ----
    if(useSamples) {
        phraseBar - chordBegin[chordIdx] => int bic;
        if(s == 0 && arrLvl >= 2 && bic == chordLen[chordIdx] - 1 &&
           (chordIdx == 3 || (seed + phraseRepeat + chordIdx) % 3 == 0)) {
            -3.0 => smpWash.rate; smpWash.samples() - 1 => smpWash.pos; 2.0 => smpWashG.gain;
        }
        if(s == 0 && arrLvl >= 2 && bic == 0 && (seed + phraseRepeat + chordIdx) % 3 == 1) {
            0.5 => smpBelltree.rate; 0 => smpBelltree.pos; 1.2 => smpBelltreeG.gain;
        }
        if(arrLvl >= 2 && stepCount % 97 == 40) { 1.0 => smpTriangle.rate; 0 => smpTriangle.pos; 1.0 => smpTriangleG.gain; }
        if(arrLvl >= 2 && stepCount % 211 == 100) { 0 => smpSizzle.pos; 1.0 => smpSizzleG.gain; }
        if(arrLvl >= 2 && stepCount % 131 == 60) { 0 => smpBells.pos; 0.5 => smpBellsG.gain; }
        if(arrLvl >= 3 && stepCount % 61 == 20) { 0 => smpShaker.pos; 0.3 => smpShakerG.gain; }
        if(arrLvl >= 3 && stepCount % 79 == 33) { 0 => smpCabasa.pos; 0.6 => smpCabasaG.gain; }
    }

    // ---- Advance phraseStep (wraps at 64) ----
    (phraseStep + 1) % 64 => phraseStep;

    // ---- SUBSTEP UPDATES ----
    for(0 => int sub; sub < SUBSTEPS; sub++) {
        now / second => tSec;

        if(introActive) {
            ((introBar - 1) * 16 + s + 1) $ float / ((introLen - 1) * 16) $ float => float q;
            if(q > 1.0) 1.0 => q;
            400.0 * (1.0 - q) * (1.0 - q) + 20.0 => hpfTarget;
        } else if(fxType == 1) {
            ((fxBar - 1) * 16 + s + 1) $ float / (fxLen * 16) $ float => float p;
            20.0 + p * p * 400.0 => hpfTarget;
        } else {
            20.0 => hpfTarget;
        }
        sm(rvWetC, rvWetT, 1.2) => rvWetC;
        sm(rvFbC, rvFbT, 1.2) => rvFbC;
        rvWetC => rvOutL.gain; rvWetC => rvOutR.gain;
        for(0 => int i; i < 4; i++) rvFbC => rvG[i].gain;

        // Drone: FM depth and filters drift over tens of seconds
        sm(droneAmpCurrent, droneAmpTarget, 2.5) => droneAmpCurrent;
        droneAmpCurrent => droneG.gain;
        if(mood == 1) {
            70.0 + 90.0 * Math.sin(TAU * tSec / 63.0) => droneModTarget;
            420.0 + 220.0 * Math.sin(TAU * tSec / 47.0) => droneFilt.freq;
            200.0 + 100.0 * Math.sin(TAU * tSec / 31.0) => droneWF.freq;
        } else {
            45.0 + 60.0 * Math.sin(TAU * tSec / 71.0) => droneModTarget;
            520.0 + 260.0 * Math.sin(TAU * tSec / 53.0) => droneFilt.freq;
            300.0 + 150.0 * Math.sin(TAU * tSec / 37.0) => droneWF.freq;
        }
        sm(droneMod.gain(), droneModTarget, 3.0) => droneMod.gain;
        // Pitch glide to the chord root, detuned pair with slow drift
        if(droneT > 0.0) {
            sm(droneCarr.freq(), droneT, 0.9) => droneCarr.freq;
            sm(subDrone.freq(), subT, 0.9) => subDrone.freq;
            subDrone.freq() => subSin.freq;
        }
        droneCarr.freq() * 1.5 => droneMod.freq;
        droneCarr.freq() * 0.998 => droneWarm1.freq;
        droneCarr.freq() * (1.002 + 0.0015 * Math.sin(TAU * tSec / 37.0)) => droneWarm2.freq;

        sm(subAmpCurrent, subAmpTarget, 2.5) => subAmpCurrent;
        subAmpCurrent => subG.gain;

        // Pad: breathing amplitude + filter LFO (rate follows arrangement and phrase position)
        padBreathPhase + 0.0112 => padBreathPhase;
        0.0075 => float padLfoRate;
        if(arrLvl >= 3) padLfoRate * 1.4 => padLfoRate;
        if(phraseBar % 4 == 2) padLfoRate * 1.3 => padLfoRate;
        if(phraseBar >= 12) padLfoRate * 0.7 => padLfoRate;
        padLfoPhase + padLfoRate => padLfoPhase;
        padAmpTarget * (0.82 + 0.18 * Math.sin(padBreathPhase)) => float padBreathGain;
        sm(padAmpCurrent, padBreathGain, 1.5) => padAmpCurrent;
        padAmpCurrent => padGL.gain; padAmpCurrent => padGR.gain;
        Math.sin(padLfoPhase) * 350.0 => float padLfoMod;
        sm(padFiltL.freq(), padFiltTarget + padLfoMod, 1.8) => float pf;
        pf => padFiltL.freq;
        pf * (1.0 + 0.04 * Math.sin(padLfoPhase * 0.7 + 1.0)) => padFiltR.freq;

        // Pad and shimmer banks crossfade over about 2.4 s; the idle bank is retuned before it fades in
        if(padXf < 1.0) {
            padXf + subDt / 2.4 => padXf;
            if(padXf > 1.0) 1.0 => padXf;
        }
        Math.sin(padXf * 1.5707963) => float gIn;
        Math.cos(padXf * 1.5707963) => float gOut;
        gIn => padBG[padBank * 2].gain; gIn => padBG[padBank * 2 + 1].gain;
        gOut => padBG[(1 - padBank) * 2].gain; gOut => padBG[(1 - padBank) * 2 + 1].gain;
        0.002 * Math.sin(TAU * tSec / 37.0) => float drift;
        for(0 => int bk; bk < 2; bk++) {
            padBase[bk * 3] => float f0; padBase[bk * 3 + 1] => float f1; padBase[bk * 3 + 2] => float f2;
            f0 * 0.997 => padO[bk * 6].freq; f0 * (1.003 + drift) => padO[bk * 6 + 1].freq;
            f1 * 0.997 => padO[bk * 6 + 2].freq; f1 * (1.003 - drift) => padO[bk * 6 + 3].freq;
            f2 * 0.998 => padO[bk * 6 + 4].freq; f2 * (1.002 + drift * 0.7) => padO[bk * 6 + 5].freq;
        }
        // Shimmer: slowly detuned partials with their own vibrato, not a static organ chord
        for(0 => int bk; bk < 2; bk++) {
            shimBank[bk * 3] * (1.0 + 0.004 * Math.sin(TAU * tSec / 13.0)) => shimO[bk * 4].freq;
            shimBank[bk * 3 + 1] * (1.0 + 0.004 * Math.sin(TAU * tSec / 17.0 + 1.0)) => shimO[bk * 4 + 1].freq;
            shimBank[bk * 3 + 1] * (1.0 + 0.004 * Math.sin(TAU * tSec / 19.0 + 2.0) + 0.003) => shimO[bk * 4 + 2].freq;
            shimBank[bk * 3 + 2] * (1.0 + 0.004 * Math.sin(TAU * tSec / 23.0 + 3.0)) => shimO[bk * 4 + 3].freq;
        }
        gIn => shimBG[padBank * 2].gain; gIn => shimBG[padBank * 2 + 1].gain;
        gOut => shimBG[(1 - padBank) * 2].gain; gOut => shimBG[(1 - padBank) * 2 + 1].gain;

        // Shimmer: slow fade in/out, with breathing on its own 41 s loop
        sm(shimAmpCurrent, shimAmpTarget, 3.0) => shimAmpCurrent;
        (0.6 + 0.4 * Math.sin(TAU * tSec / 41.0)) => float shimLoop;
        shimAmpCurrent * shimLoop * (0.7 + 0.3 * Math.sin(TAU * tSec / 8.3)) => shimGL.gain;
        shimAmpCurrent * shimLoop * (0.7 + 0.3 * Math.sin(TAU * tSec / 11.7 + 1.0)) => shimGR.gain;

        sm(pngAmpCurrent, pngAmpTarget, 2.5) => pngAmpCurrent;
        pngAmpCurrent => pngG.gain;
        mgHiss * hissLv => hissGL.gain; mgHiss * hissLv => hissGR.gain;

        // Strings: slow attack and release, bowed
        if(strAmpTarget > strAmpCurrent) sm(strAmpCurrent, strAmpTarget, 3.0) => strAmpCurrent;
        else sm(strAmpCurrent, strAmpTarget, 4.0) => strAmpCurrent;
        strAmpCurrent => strGL.gain; strAmpCurrent => strGR.gain;
        if(strAmpTarget > 0.002) strAmpTarget * 0.9994 => strAmpTarget;
        sm(strFiltL.freq(), strFiltTarget, 4.0) => float sf;
        sf => strFiltL.freq; sf => strFiltR.freq;
        if(strFiltTarget > 1200.0) strFiltTarget * 0.99998 => strFiltTarget;
        sm(strF1, strT1, 0.9) => strF1;
        sm(strF2, strT2, 0.9) => strF2;
        strF1 * 0.999 => str1a.freq; strF1 * (1.001 + 0.0008 * Math.sin(TAU * tSec / 29.0)) => str1b.freq;
        strF2 * 0.998 => str2a.freq; strF2 * (1.002 - 0.0008 * Math.sin(TAU * tSec / 41.0)) => str2b.freq;

        // Lead layer gate (fast in, slow out)
        if(arpAmpTarget > arpAmpCurrent) sm(arpAmpCurrent, arpAmpTarget, 0.6) => arpAmpCurrent;
        else sm(arpAmpCurrent, arpAmpTarget, 3.0) => arpAmpCurrent;
        arpAmpCurrent => arpG.gain;

        // Texture breath
        sm(texBPL.freq(), texBPT, 2.0) => float tf;
        tf => texBPL.freq; tf * 1.13 => texBPR.freq;
        sm(texAmpCurrent, texAmpTarget, 1.5) => texAmpCurrent;
        texAmpCurrent => texGL.gain; texAmpCurrent => texGR.gain;
        if(texAmpTarget > 0.001) texAmpTarget * 0.9994 => texAmpTarget;

        // Master
        sm(masterGain, masterTarget, 8.9) => masterGain;
        masterGain * volume * 0.88 => float mg;
        mg => mgHiss;
        mg => voiceL.gain; mg => voiceR.gain; mg => rvSend.gain;

        stepDur / SUBSTEPS => now;
    }

    stepCount + 1 => stepCount;
}
