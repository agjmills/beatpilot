// dnb.ck - Beatpilot Drum & Bass Engine
// 174 BPM, breakbeat patterns, heavy sub bass, atmospheric leads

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

// ============ SAMPLE DETECTION ============
me.dir() + "/../samples/dnb/" => string smpDir;
0 => int useSamples;

// ============ CLOCK ============
174.0 => float BPM;
(60.0 / BPM / 4.0)::second => dur stepDur;
0.58 => float swingAmt;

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
0 => int variant;
0 => int drumFill;

// ============ FX STATE (occasional tension/release) ============
0 => int fxType;  // 0=none, 1=hpf_sweep, 2=reverb_wash, 3=delay_swell
0 => int fxBar;
0 => int fxLen;
20.0 => float hpfCur;
20.0 => float hpfTarget;
0.09 => float rvMixBase;
0.09 => float rvMixCur;
0.0 => float rvAddCur;
0.40 => float ldFbBase;
0.30 => float ldOutBase;
0.40 => float ldFbCur;
0.30 => float ldOutCur;

// ============ INTRO STATE (call to the dancefloor) ============
0 => int introActive;
0 => int introBar;
0 => int introLen;

// ============ PHRASE / CHORD PROGRESSION ============
// Degrees of the 7-note harmony mode (hScales), not of the melody scale
[[0, 3, 4, 2], [0, 4, 3, 1], [0, 3, 5, 2], [0, 4, 1, 3], [0, 5, 3, 1]] @=> int progs[][];
0 => int progIdx;
0 => int chordIdx;
0 => int chordRoot;
0 => int phraseBar;
0 => int phraseRepeat;
int chordSub[4];
64 => int PHRASE_LEN;
int motif[64];          // lead: harmony degrees per step
int bassLine[64];       // bass: harmony degrees per step
0 => int motifGenerated;
0 => int phraseStep;
0 => int peakStep;      // bar-3 note that jumps an octave in rep 2
int arrangement[16];    // 1=bass, 2=+pad/stab, 3=+lead
int drumLvl[16];        // 1=tops only, 2=full, 3=build (no kick or backbeat), 4=half-time
int hookLine[64];       // reese answer to the lead: harmony degrees per step
0 => int formIdx;       // pass type within the 6-pass form
0 => int pendEnergy;
0 => int pendFlag;
0 => int motifVarOff;
5 => int scaleLen;      // notes in the melody scale
0 => int lastLm;       // previous lead note before any octave jump
0 => int lastLmT;
64 => int leadRoot;     // MIDI of the chord root the lead is built on
0 => int curScale;

// ============ SCALES ============
// Melody scales (shown in the now file) and the 7-note mode that builds the harmony
[[0,2,4,7,9], [0,3,5,7,10], [0,2,3,5,7,8,11], [0,2,3,5,7,8,10]] @=> int scales[][];
[[0,2,4,5,7,9,11], [0,2,3,5,7,8,10], [0,2,3,5,7,8,11], [0,2,3,5,7,8,10]] @=> int hScales[][];
[0, 1, 2, 4, 5] @=> int pentMaj[];
[0, 2, 3, 4, 6] @=> int pentMin[];

// ============ MASTER BUS ============
Gain masterL => HPF fxHPFL => Dyno limL => dac.left;
Gain masterR => HPF fxHPFR => Dyno limR => dac.right;
20.0 => fxHPFL.freq; 0.8 => fxHPFL.Q;
20.0 => fxHPFR.freq; 0.8 => fxHPFR.Q;
limL.limit(); 0.7 => limL.thresh; 5::ms => limL.attackTime; 100::ms => limL.releaseTime;
limR.limit(); 0.7 => limR.thresh; 5::ms => limR.attackTime; 100::ms => limR.releaseTime;
0.0 => masterL.gain; 0.0 => masterR.gain;

// ============ REVERB (send bus: pad, lead, snare, stab) ============
Gain rvSend => HPF rvIn;
220.0 => rvIn.freq;
DelayL rv1; DelayL rv2; DelayL rv3; DelayL rv4;
LPF rvF1; LPF rvF2; LPF rvF3; LPF rvF4;
Gain rvFb1; Gain rvFb2; Gain rvFb3; Gain rvFb4;
Gain rvWetL => masterL;
Gain rvWetR => masterR;
rvIn => rv1 => rvF1 => rvFb1 => rv3;
rvIn => rv2 => rvF2 => rvFb2 => rv4;
rvIn => rv3 => rvF3 => rvFb3 => rv1;
rvIn => rv4 => rvF4 => rvFb4 => rv2;
rvF1 => rvWetL; rvF3 => rvWetL;
rvF2 => rvWetR; rvF4 => rvWetR;
0.12::second => rv1.max; 0.1073::second => rv1.delay;
0.16::second => rv2.max; 0.1423::second => rv2.delay;
0.2::second => rv3.max; 0.1847::second => rv3.delay;
0.28::second => rv4.max; 0.2531::second => rv4.delay;
[0.35, 0.33, 0.31, 0.30] @=> float rvFbBase[];
3000.0 => rvF1.freq; 2800.0 => rvF2.freq; 2500.0 => rvF3.freq; 2200.0 => rvF4.freq;

fun void applyRv() {
    rvMixCur => rvWetL.gain; rvMixCur => rvWetR.gain;
    rvFbBase[0] + rvAddCur => rvFb1.gain; rvFbBase[1] + rvAddCur => rvFb2.gain;
    rvFbBase[2] + rvAddCur => rvFb3.gain; rvFbBase[3] + rvAddCur => rvFb4.gain;
}
applyRv();

// ============ SAMPLE BUFFERS ============
SndBuf smpKick => Gain smpKickG;
SndBuf smpSnare => Gain smpSnareG;
SndBuf smpSnareGhost => Gain smpSnareGhostG;
SndBuf smpHat => Gain smpHatG;
SndBuf smpHatOpen => Gain smpHatOpenG;
SndBuf smpCrash => Gain smpCrashG;
0.0 => smpCrashG.gain;
0 => int useCrashSmp;
0.0 => smpKickG.gain; 0.0 => smpSnareG.gain; 0.0 => smpSnareGhostG.gain;
0.0 => smpHatG.gain; 0.0 => smpHatOpenG.gain;

// RMS-matched to the synth drums; the raw samples peak 23-30 dB below full scale
8.9 => float kSmpKick;
2.6 => float kSmpSn;
13.5 => float kSmpSnG;
22.0 => float kSmpHat;
44.0 => float kSmpOh;

0.0 => float smpKickAmp;
0.0 => float smpHatAmp;
0.0 => float smpOhAmp;
0.0 => float smpCrashAmp;
3.9 => float kSmpCr;

FileIO smpTest;
if(smpTest.open(smpDir + "kick.wav", FileIO.READ)) {
    smpTest.close();
    smpKick.read(smpDir + "kick.wav");
    smpSnare.read(smpDir + "snare.wav");
    smpSnareGhost.read(smpDir + "snare_ghost.wav");
    smpHat.read(smpDir + "hat_closed.wav");
    smpHatOpen.read(smpDir + "hat_open.wav");
    smpKick.samples() => smpKick.pos;
    smpSnare.samples() => smpSnare.pos;
    smpSnareGhost.samples() => smpSnareGhost.pos;
    smpHat.samples() => smpHat.pos;
    smpHatOpen.samples() => smpHatOpen.pos;
    1 => useSamples;
    <<< "Beatpilot [dnb]: samples loaded" >>>;
    if(smpTest.open(smpDir + "crash.wav", FileIO.READ)) {
        smpTest.close();
        smpCrash.read(smpDir + "crash.wav");
        smpCrash.samples() => smpCrash.pos;
        1 => useCrashSmp;
    }
} else {
    <<< "Beatpilot [dnb]: no samples found, using synthesis" >>>;
}

// ============ VOICE PANNING ============
Pan2 pKick; pKick.left => masterL; pKick.right => masterR;
Pan2 pSub; pSub.left => masterL; pSub.right => masterR;
Pan2 pSn; pSn.left => masterL; pSn.right => masterR;
Pan2 pHat; pHat.left => masterL; pHat.right => masterR;
Pan2 pOh; pOh.left => masterL; pOh.right => masterR;
Pan2 pPadA; pPadA.left => masterL; pPadA.right => masterR;
Pan2 pPadB; pPadB.left => masterL; pPadB.right => masterR;
Pan2 pLead; pLead.left => masterL; pLead.right => masterR;
Pan2 pStab; pStab.left => masterL; pStab.right => masterR;
Pan2 pRiser; pRiser.left => masterL; pRiser.right => masterR;
Pan2 pCr; pCr.left => masterL; pCr.right => masterR;
Pan2 pSh; pSh.left => masterL; pSh.right => masterR;
Pan2 pRd; pRd.left => masterL; pRd.right => masterR;
0.2 => pCr.pan; 0.35 => pSh.pan; -0.25 => pRd.pan;
-0.3 => pHat.pan; 0.3 => pOh.pan;
-0.4 => pPadA.pan; 0.4 => pPadB.pan;
0.25 => pStab.pan;

smpKickG => pKick;
smpSnareG => pSn; smpSnareGhostG => pSn;
smpSnareG => rvSend; smpSnareGhostG => rvSend;
smpHatG => pHat; smpHatOpenG => pOh;
smpCrashG => pCr; smpCrashG => rvSend;

// ============ VELOCITY MAPS ============
[1.0, 0.0, 0.5, 0.0, 1.0, 0.0, 0.6, 0.3, 0.9, 0.0, 0.7, 0.3, 1.0, 0.0, 0.5, 0.4] @=> float snVel[];
[1.0, 0.3, 0.6, 0.3, 0.9, 0.3, 0.7, 0.4, 1.0, 0.3, 0.6, 0.35, 0.9, 0.35, 0.7, 0.5] @=> float hatVel[];
[1.0, 0.0, 0.0, 0.0, 0.85, 0.0, 0.9, 0.0, 0.95, 0.0, 0.85, 0.0, 0.8, 0.7, 0.0, 0.0] @=> float kickVel[];

// ============ KICK ============
SinOsc kickOsc => Gain kickG => pKick;
0.0 => kickOsc.gain;
0.36 => kickG.gain;
Noise kickClick => BPF kickClickBP => ADSR kickClickEnv => kickG;
3500.0 => kickClickBP.freq; 1.5 => kickClickBP.Q;
kickClickEnv.set(0.2::ms, 8::ms, 0.0, 3::ms);
0.3 => kickClick.gain;
0 => int kickGen;
1.0 => float kickDuck;  // sidechain: sub/reese duck under each kick

[[1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [1,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0],
 [1,0,0,0,0,0,1,0,0,0,1,0,0,0,0,0],
 [1,0,0,0,0,0,1,0,0,0,1,0,0,1,0,0]] @=> int kPatA[][];

[[1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [1,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0],
 [1,0,1,0,0,0,0,0,0,0,1,0,0,0,0,0],
 [1,0,1,0,0,0,0,0,0,0,1,1,0,0,0,0]] @=> int kPatB[][];

// ============ SNARE ============
Noise snN => BPF snBP => ADSR snEnv => Gain snG => pSn;
snG => rvSend;
1800.0 => snBP.freq; 1.5 => snBP.Q;
snEnv.set(0.3::ms, 80::ms, 0.0, 30::ms);
0.0 => snG.gain;
SinOsc snBody => ADSR snBodyEnv => snG;
190.0 => snBody.freq; 0.45 => snBody.gain;
snBodyEnv.set(0.5::ms, 45::ms, 0.0, 10::ms);

[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0],
 [0,0,0,0,1,0,0,0,0,1,0,0,1,0,0,0]] @=> int snPatA[][];

[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0],
 [0,0,0,0,1,0,0,1,0,0,0,0,1,0,0,1],
 [0,0,0,0,1,0,0,1,0,1,0,0,1,0,0,1]] @=> int snPatB[][];

// Ghost snares sit around the kicks, not on them
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,1,0,0,0,0,0,0,1,0],
 [0,0,0,1,0,0,0,1,0,1,0,0,0,0,1,0]] @=> int snGhost[][];

// ============ HATS ============
Noise chN => HPF chHP => ADSR chEnv => Gain chG => pHat;
9000.0 => chHP.freq;
chEnv.set(0.3::ms, 18::ms, 0.0, 5::ms);
0.05 => chG.gain;

Noise ohN => BPF ohBP => ADSR ohEnv => Gain ohG => pOh;
10000.0 => ohBP.freq; 1.5 => ohBP.Q;
ohEnv.set(1::ms, 120::ms, 0.03, 80::ms);
0.04 => ohG.gain;

[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0],
 [1,0,1,0,1,0,1,0,1,0,1,0,1,0,1,0],
 [1,0,1,1,1,0,1,0,1,0,1,1,1,0,1,0]] @=> int chPat[][];

[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,1],
 [0,0,0,0,0,0,0,1,0,0,0,1,0,0,1,0]] @=> int ohPat[][];

// Energy-3 tops: 16th shaker and an offbeat ride
Noise shN => BPF shBP => ADSR shEnv => Gain shG => pSh;
7000.0 => shBP.freq; 2.0 => shBP.Q;
shEnv.set(0.3::ms, 20::ms, 0.0, 6::ms);
0.0 => shG.gain;
Noise rdN => BPF rdBP => ADSR rdEnv => Gain rdG => pRd;
9000.0 => rdBP.freq; 3.0 => rdBP.Q;
rdEnv.set(1::ms, 200::ms, 0.0, 100::ms);
0.0 => rdG.gain;

Noise crN => HPF crHP => ADSR crEnv => Gain crG => pCr;
crG => rvSend;
6000.0 => crHP.freq;
crEnv.set(1::ms, 900::ms, 0.0, 300::ms);
0.0 => crG.gain;

// ============ SUB BASS (follows chord root) ============
SinOsc subOsc => ADSR subEnv => Gain subG => pSub;
subEnv.set(3::ms, 60::ms, 0.85, 50::ms);
0.0 => subG.gain;
0 => int bassHold;      // steps left before the bass note releases
0.0 => float subAmpTarget;
0.0 => float subAmpCurrent;

// ============ REESE BASS (three detuned saws, answers the lead) ============
SawOsc reese1 => LPF reeseFilt => ADSR reeseEnv => Gain reeseG => pSub;
SawOsc reese2 => reeseFilt;
SawOsc reese3 => reeseFilt;
0.3 => reese1.gain; 0.3 => reese2.gain; 0.3 => reese3.gain;
800.0 => reeseFilt.freq; 3.0 => reeseFilt.Q;
reeseEnv.set(5::ms, 80::ms, 0.8, 70::ms);
0.0 => reeseG.gain;
0.0 => float reeseLvl;  // layer target (arrangement-gated)
0.0 => float reeseCur;
800.0 => float reeseFiltTarget;
800.0 => float reeseFiltCur;
100.0 => float reeseFreqT;
100.0 => float reeseFreqCur;
0.0 => float reeseLfo;
0 => int reeseHold;

// ============ PAD (detuned pairs, split left/right) ============
TriOsc pad1a => LPF padFiltA => Gain padGA => pPadA;
TriOsc pad2a => padFiltA;
TriOsc pad3a => padFiltA;
TriOsc pad1b => LPF padFiltB => Gain padGB => pPadB;
TriOsc pad2b => padFiltB;
TriOsc pad3b => padFiltB;
padGA => rvSend; padGB => rvSend;
0.25 => pad1a.gain; 0.25 => pad1b.gain;
0.25 => pad2a.gain; 0.25 => pad2b.gain;
0.20 => pad3a.gain; 0.20 => pad3b.gain;
1400.0 => padFiltA.freq; 0.8 => padFiltA.Q;
1400.0 => padFiltB.freq; 0.8 => padFiltB.Q;
0.0 => padGA.gain; 0.0 => padGB.gain;
0.0 => float padAmpTarget;
0.0 => float padAmpCurrent;
1400.0 => float padFiltTarget;
0.0 => float padLfoPhase;
float padBaseB[3];

// ============ LEAD (FM bell) ============
SinOsc ldMod => SinOsc ldCarr => LPF ldFilt => ADSR ldEnv => Gain ldDry => pLead;
ldEnv.set(3::ms, 220::ms, 0.3, 280::ms);
0 => int ldHold;
2 => ldCarr.sync; // FM mode
0.5 => ldCarr.gain;
80.0 => ldMod.gain;
1200.0 => ldFilt.freq; 1.2 => ldFilt.Q;
0.0 => ldDry.gain;
0.0 => float ldAmpTarget;
0.0 => float ldAmpCurrent;
0.0 => float ldFiltEnv;     // per-note filter/FM-depth envelope, decays in the control shred
1500.0 => float ldFiltRange;
80.0 => float ldModDepth;

// Dual delay: dotted-eighth left, quarter right; wet tapped outside the loops
ldDry => rvSend;
ldDry => DelayL ldDlyL => LPF ldDlyFL => Gain ldDlyFbL => ldDlyL;
ldDlyFL => Gain ldDlyOutL => masterL;
ldDry => DelayL ldDlyR => LPF ldDlyFR => Gain ldDlyFbR => ldDlyR;
ldDlyFR => Gain ldDlyOutR => masterR;
(stepDur * 3) => ldDlyL.max => ldDlyL.delay;
(stepDur * 4) => ldDlyR.max => ldDlyR.delay;
2800.0 => ldDlyFL.freq; 2800.0 => ldDlyFR.freq;

fun void applyLd() {
    ldFbCur => ldDlyFbL.gain; ldFbCur => ldDlyFbR.gain;
    ldOutCur => ldDlyOutL.gain; ldOutCur => ldDlyOutR.gain;
}
applyLd();

// ============ STAB (chord hits) ============
SawOsc stab1 => LPF stabFilt => ADSR stabEnv => Gain stabG => pStab;
SawOsc stab2 => stabFilt;
SawOsc stab3 => stabFilt;
stabG => rvSend;
0.2 => stab1.gain; 0.2 => stab2.gain; 0.2 => stab3.gain;
2500.0 => stabFilt.freq; 2.0 => stabFilt.Q;
stabEnv.set(1::ms, 120::ms, 0.0, 60::ms);
0.0 => stabG.gain;

// ============ RISER / IMPACT ============
Noise riserN => BPF riserBP => Gain riserG => pRiser;
500.0 => riserBP.freq; 4.0 => riserBP.Q;
0.0 => riserG.gain;
500.0 => float riserFreqTarget;

SinOsc impactOsc => pSub;
0.0 => impactOsc.gain;
0.0 => float impactAmp;

// ============ TRANSITION STATE ============
0 => int transition;     // 4 = fade to silence
0 => int transitionBars;

// ============ HELPERS ============
fun int floorDiv(int a, int b) {
    a / b => int q;
    if((a % b != 0) && ((a < 0) != (b < 0))) q - 1 => q;
    return q;
}

fun int wrap(int a, int b) {
    return a - floorDiv(a, b) * b;
}

fun int iabs(int a) {
    if(a < 0) return -a;
    return a;
}

fun float ka(float tauMs) {
    return 1.0 - Math.exp(-1.0 / tauMs);
}

fun float jitter(int n) {
    (n * 1103515245 + 12345) & 0x7fffffff => int h;
    return ((h >> 8) % 1001 - 500) / 10000.0;
}

fun void setHPF(float f) {
    f => fxHPFL.freq;
    f => fxHPFR.freq;
}

// Harmonic minor's raised 7th is used over V only; every other chord uses natural minor
fun int modeFor(int root) {
    if(scaleType == 2 && wrap(root, 7) != 4) return 3;
    return scaleType;
}

fun int hsdIn(int mode, int degree) {
    hScales[mode] @=> int scl[];
    floorDiv(degree, 7) => int oct;
    return scl[degree - oct * 7] + oct * 12;
}

fun int hsd(int degree) {
    return hsdIn(curScale, degree);
}

fun int chordReal(int root) {
    modeFor(root) => int m;
    hsdIn(m, root + 2) - hsdIn(m, root) => int third;
    hsdIn(m, root + 4) - hsdIn(m, root) => int fifth;
    return fifth == 7 && (third == 3 || third == 4);
}

fun void setChord(int root) {
    root => chordRoot;
    modeFor(root) => curScale;
}

// Melody-scale degree to harmony degree; pentatonic scales sit inside their 7-note parent
fun int hd(int md) {
    if(scaleType > 1) return md;
    floorDiv(md, 5) => int oct;
    md - oct * 5 => int r;
    if(scaleType == 0) return oct * 7 + pentMaj[r];
    return oct * 7 + pentMin[r];
}

fun int isCT(int d) {
    wrap(d, 7) => int w;
    return w == 0 || w == 2 || w == 4;
}

fun int snapCT(int d) {
    if(isCT(d)) return d;
    if(isCT(d - 1)) return d - 1;
    return d + 1;
}

fun int gapAfter(int arr[], int p) {
    1 => int g;
    while(g < 16 && arr[(p + g) % PHRASE_LEN] == REST) g + 1 => g;
    return g;
}

// Strong beats and long notes become chord tones; the rest must move by step
fun void snapLine(int arr[], int heldGap) {
    for(0 => int p; p < PHRASE_LEN; p++) {
        if(arr[p] != REST) {
            if(p % 16 == 0 || p % 16 == 8 || gapAfter(arr, p) >= heldGap) snapCT(arr[p]) => arr[p];
        }
    }
    REST => int prev;
    for(0 => int p; p < PHRASE_LEN; p++) {
        if(arr[p] != REST) {
            arr[(p + gapAfter(arr, p)) % PHRASE_LEN] => int next;
            if(!isCT(arr[p]) && iabs(arr[p] - prev) > 1 && iabs(arr[p] - next) > 1) snapCT(arr[p]) => arr[p];
            arr[p] => prev;
        }
    }
}

// A cell survives snapping when it still has two different pitches and is not a, b, a
fun int cellGood(int l1, int rs, int cp[]) {
    int tmp[64];
    for(0 => int i; i < PHRASE_LEN; i++) REST => tmp[i];
    hd(0) => tmp[cp[0]]; hd(l1) => tmp[cp[1]]; hd(l1 + rs) => tmp[cp[2]];
    snapLine(tmp, 4);
    return tmp[cp[0]] != tmp[cp[2]] && (tmp[cp[0]] != tmp[cp[1]] || tmp[cp[1]] != tmp[cp[2]]);
}

fun int nearestOct(int pc, int ref) {
    ref - wrap(ref - pc, 12) => int lo;
    if(ref - lo > 6) return lo + 12;
    return lo;
}

fun void updateLeadRoot() {
    nearestOct(wrap(key + hsd(chordRoot), 12), leadRoot) => int r;
    if(r > 72) r - 12 => r;
    if(r < 54) r + 12 => r;
    r => leadRoot;
}

// Note `deg` harmony degrees above the chord root, root folded into [lo, lo+12)
fun int fold(int midi, int lo) {
    while(midi < lo) midi + 12 => midi;
    while(midi >= lo + 12) midi - 12 => midi;
    return midi;
}

fun int chordNote(int deg, int lo) {
    fold(key + hsd(chordRoot), lo) => int r;
    return r + hsd(chordRoot + deg) - hsd(chordRoot);
}

// ============ LEAD MOTIF + BASS LINE (cell-based) ============
fun void generateMotif() {
    seed => int s;
    int mm[64];
    int bb[64];
    for(0 => int i; i < PHRASE_LEN; i++) { REST => mm[i]; REST => bb[i]; }

    int cellDeg[3];
    int cellPos[3];
    [[0, 6, 12], [0, 8, 14], [0, 4, 10], [2, 8, 12], [0, 6, 10]] @=> int cellRhythms[][];
    cellRhythms[(s / 11) % cellRhythms.cap()] @=> int cR[];
    cR[0] => cellPos[0]; cR[1] => cellPos[1]; cR[2] => cellPos[2];

    [1, 2, -1, 2, 1, -2] @=> int leaps[];
    [-1, 0, 1, -1, 0] @=> int resolves[];
    leaps[s % leaps.cap()] => int leap1;
    resolves[(s / 7) % resolves.cap()] => int resolve;
    0 => int found;
    for(0 => int k; k < leaps.cap() && !found; k++) {
        for(0 => int j; j < resolves.cap() && !found; j++) {
            leaps[(s + k) % leaps.cap()] => int l1;
            resolves[((s / 7) + j) % resolves.cap()] => int rs;
            if(cellGood(l1, rs, cellPos)) { l1 => leap1; rs => resolve; 1 => found; }
        }
    }
    0 => cellDeg[0]; leap1 => cellDeg[1]; leap1 + resolve => cellDeg[2];

    (s / 13 + motifVarOff) % 3 => int varType;

    // Bar 1: cell
    for(0 => int i; i < 3; i++) cellDeg[i] => mm[cellPos[i]];

    // Bar 2: cell varied
    if(varType == 0) {
        for(0 => int i; i < 3; i++) cellDeg[i] + 2 => mm[16 + cellPos[i]];
    } else if(varType == 1) {
        cellDeg[0] => mm[16 + cellPos[0]];
        cellDeg[0] - leap1 => mm[16 + cellPos[1]];
        cellDeg[0] - leap1 - resolve => mm[16 + cellPos[2]];
    } else {
        for(0 => int i; i < 3; i++) cellDeg[2 - i] + 1 => mm[16 + cellPos[i]];
    }

    // Bar 3: cell twice in half-bar spacing, transposed to the chord's 5th then
    // the original with a stepwise approach
    3 => int t3;
    if(scaleLen == 7) 4 => t3;
    for(0 => int i; i < 3; i++) {
        (cellPos[i] - cellPos[0]) / 3 => int c;
        cellDeg[i] + t3 => mm[32 + c];
        cellDeg[i] => mm[32 + 8 + c];
    }
    cellDeg[0] - 1 => mm[32 + 7];

    // Bar 4: half the cell, resolve to the root
    cellDeg[1] => mm[48];
    0 => mm[58];

    // Bass: root on the two-step kick, cell interval as the passing tone
    0 => bb[0]; cellDeg[1] => bb[10]; 0 => bb[14];
    if(varType == 0) {
        2 => bb[16]; cellDeg[1] + 2 => bb[26]; 2 => bb[30];
    } else if(varType == 1) {
        0 => bb[16]; 0 - leap1 => bb[26]; 0 => bb[30];
    } else {
        1 => bb[16]; cellDeg[2] + 1 => bb[26]; 1 => bb[30];
    }
    0 => bb[32]; cellDeg[1] => bb[38]; t3 => bb[42]; cellDeg[1] + t3 => bb[46];
    0 => bb[48];
    0 => bb[58];

    for(0 => int i; i < PHRASE_LEN; i++) {
        if(mm[i] != REST) hd(mm[i]) => motif[i]; else REST => motif[i];
        if(bb[i] != REST) hd(bb[i]) => bassLine[i]; else REST => bassLine[i];
    }
    snapLine(motif, 4);
    snapLine(bassLine, 4);

    32 => peakStep;
    for(32 => int i; i < 48; i++) {
        if(motif[i] != REST && (motif[peakStep] == REST || motif[i] > motif[peakStep])) i => peakStep;
    }

    // Hook: the cell inverted, answering each lead note three steps later in the gaps
    for(0 => int i; i < PHRASE_LEN; i++) REST => hookLine[i];
    for(0 => int b; b < 4; b++) {
        for(0 => int i; i < 3; i++) {
            if(b < 3 || i == 0) {
                b * 16 + cellPos[i] + 3 => int hp;
                if(cellPos[i] + 3 < 16 && motif[hp] == REST) hd(-cellDeg[i]) => hookLine[hp];
            }
        }
    }
    snapLine(hookLine, 4);

    // Form: six 16-bar passes. Arrangement moves in 4-bar blocks aligned with the motif.
    [[1,1,1,1, 3,3,3,3, 2,2,2,2, 3,3,3,3],
     [2,2,2,2, 3,3,3,3, 3,3,3,3, 2,2,2,2],
     [3,3,3,3, 3,3,3,3, 2,2,2,2, 2,2,2,2],
     [2,2,2,2, 3,3,3,3, 2,2,2,2, 2,2,2,2],
     [3,3,3,3, 3,3,3,3, 3,3,3,3, 3,3,3,3],
     [1,1,1,1, 2,2,2,2, 1,1,1,1, 2,2,2,2]] @=> int arrT[][];
    phraseRepeat % 6 => formIdx;
    formIdx => int f;
    if((s / 17) % 2 == 1) { if(f == 1) 2 => f; else if(f == 2) 1 => f; }
    for(0 => int i; i < 16; i++) {
        arrT[f][i] => arrangement[i];
        2 => drumLvl[i];
        if(formIdx == 3) {
            if(i < 8) 4 => drumLvl[i]; else if(i < 12) 1 => drumLvl[i]; else 3 => drumLvl[i];
        }
        if(formIdx == 5) 4 => drumLvl[i];
    }

    0 => phraseStep;
    1 => motifGenerated;
}

// ============ DRUM VOICES ============
fun void kickShred(float vel, int gen) {
    now => time t0;
    while(gen == kickGen) {
        (now - t0) / 1::ms => float t;
        if(t > 150.0) break;
        50.0 + 170.0 * Math.exp(-t / 9.0) => kickOsc.freq;
        vel * Math.exp(-t / 28.0) * (1.0 - t / 150.0) => kickOsc.gain;
        1::ms => now;
    }
    if(gen == kickGen) 0.0 => kickOsc.gain;
}

fun void playKick(float vel) {
    0.25 => kickDuck;
    if(useSamples) {
        Math.random2f(0.98, 1.02) => smpKick.rate;
        0 => smpKick.pos;
        vel * kSmpKick => smpKickAmp;
    } else {
        kickGen + 1 => kickGen;
        vel * 0.8 => kickClick.gain;
        kickClickEnv.keyOn();
        spork ~ kickShred(vel, kickGen);
    }
}

fun void snareHit(float g, int ghost) {
    if(useSamples) {
        Math.random2f(0.97, 1.03) => float r;
        if(ghost) { r => smpSnareGhost.rate; 0 => smpSnareGhost.pos; g * kSmpSnG => smpSnareGhostG.gain; }
        else { r => smpSnare.rate; 0 => smpSnare.pos; g * kSmpSn => smpSnareG.gain; }
    } else {
        g => snG.gain;
        Math.random2f(1700.0, 1950.0) => snBP.freq;
        snEnv.keyOn(); snBodyEnv.keyOn();
    }
}

fun void lateSnare(dur d, float g) {
    d => now;
    snareHit(g, 1);
}

fun void hatHit(float g) {
    if(useSamples) { Math.random2f(0.95, 1.05) => smpHat.rate; 0 => smpHat.pos; g * kSmpHat => smpHatAmp; }
    else { g => chG.gain; Math.random2f(8500.0, 10000.0) => chHP.freq; chEnv.keyOn(); }
}

fun void openHit(float g) {
    if(useSamples) { Math.random2f(0.96, 1.04) => smpHatOpen.rate; 0 => smpHatOpen.pos; g * kSmpOh => smpOhAmp; }
    else { g => ohG.gain; Math.random2f(9500.0, 10500.0) => ohBP.freq; ohEnv.keyOn(); }
}

fun void playCrash(float v) {
    if(useCrashSmp) { 0 => smpCrash.pos; v * kSmpCr => smpCrashAmp; }
    else { v * 0.25 => crG.gain; crEnv.keyOn(); }
}

// ============ CONTROL SHRED (1 ms: every continuous parameter moves here) ============
fun void control() {
    ka(170.0) => float aDuck;
    ka(300.0) => float aSub;
    ka(400.0) => float aReese;
    ka(260.0) => float aReeseF;
    ka(700.0) => float aPad;
    ka(2100.0) => float aPadF;
    ka(200.0) => float aLead;
    ka(260.0) => float aLdEnv;
    ka(40.0) => float aHpf;
    ka(1060.0) => float aMaster;
    ka(420.0) => float aRiser;
    ka(700.0) => float aImpact;
    ka(45.0) => float aSmpKick;
    ka(30.0) => float aSmpHat;
    ka(100.0) => float aSmpOh;
    ka(700.0) => float aSmpCr;
    ka(25.0) => float aGlide;
    1.0 - 1.0 / 10800.0 => float slowDecay;
    1.0 - 1.0 / 5400.0 => float reeseDecay;
    0.0 => float tms;
    while(true) {
        tms + 1.0 => tms;
        kickDuck + (1.0 - kickDuck) * aDuck => kickDuck;
        if(useSamples) {
            smpKickAmp * (1.0 - aSmpKick) => smpKickAmp; smpKickAmp => smpKickG.gain;
            smpHatAmp * (1.0 - aSmpHat) => smpHatAmp; smpHatAmp => smpHatG.gain;
            smpOhAmp * (1.0 - aSmpOh) => smpOhAmp; smpOhAmp => smpHatOpenG.gain;
            smpCrashAmp * (1.0 - aSmpCr) => smpCrashAmp; smpCrashAmp => smpCrashG.gain;
        }

        subAmpCurrent + (subAmpTarget - subAmpCurrent) * aSub => subAmpCurrent;
        subAmpCurrent * kickDuck => subG.gain;
        reeseCur + (reeseLvl - reeseCur) * aReese => reeseCur;
        reeseCur * (0.5 + 0.5 * kickDuck) => reeseG.gain;
        reeseFreqCur + (reeseFreqT - reeseFreqCur) * aGlide => reeseFreqCur;
        reeseFreqCur => reese1.freq;
        reeseFreqCur * (1.007 + 0.003 * Math.sin(tms * 0.0011)) => reese2.freq;
        reeseFreqCur * 0.9945 => reese3.freq;
        reeseLfo + 0.0022 => reeseLfo;
        reeseFiltCur + (reeseFiltTarget - reeseFiltCur) * aReeseF => reeseFiltCur;
        reeseFiltCur * (1.0 + 0.4 * Math.sin(reeseLfo)) => reeseFilt.freq;
        if(reeseFiltTarget > 300.0) reeseFiltTarget * reeseDecay => reeseFiltTarget;

        0.001 => float padLfoRate;
        if(phraseBar >= 0 && phraseBar < 16 && arrangement[phraseBar] >= 3) padLfoRate * 1.5 => padLfoRate;
        if(phraseBar % 4 == 2) padLfoRate * 1.3 => padLfoRate;
        if(phraseBar >= 12) padLfoRate * 0.7 => padLfoRate;
        padLfoPhase + padLfoRate / 21.55 => padLfoPhase;
        padAmpCurrent + (padAmpTarget - padAmpCurrent) * aPad => padAmpCurrent;
        padAmpCurrent => padGA.gain; padAmpCurrent => padGB.gain;
        padFiltA.freq() + ((padFiltTarget + Math.sin(padLfoPhase) * 250.0) - padFiltA.freq()) * aPadF => float pf;
        pf => padFiltA.freq; pf => padFiltB.freq;
        padBaseB[0] * (1.0 + 0.0004 * Math.sin(tms * 0.00015)) => pad1b.freq;
        padBaseB[1] * (1.0 + 0.0004 * Math.sin(tms * 0.00012 + 1.0)) => pad2b.freq;
        padBaseB[2] * (1.0 + 0.0004 * Math.sin(tms * 0.00018 + 2.0)) => pad3b.freq;

        ldAmpCurrent + (ldAmpTarget - ldAmpCurrent) * aLead => ldAmpCurrent;
        ldAmpCurrent => ldDry.gain;
        ldFiltEnv * (1.0 - aLdEnv) => ldFiltEnv;
        900.0 + ldFiltEnv * ldFiltRange => ldFilt.freq;
        ldModDepth * (0.35 + 0.65 * ldFiltEnv) => ldMod.gain;

        if(stabFilt.freq() > 800.0) stabFilt.freq() * slowDecay => stabFilt.freq;

        riserBP.freq() + (riserFreqTarget - riserBP.freq()) * aRiser => riserBP.freq;
        if(impactAmp > 0.001) {
            impactAmp * (1.0 - aImpact) => impactAmp;
            impactOsc.freq() * slowDecay => impactOsc.freq;
        } else { 0.0 => impactAmp; }
        impactAmp => impactOsc.gain;

        hpfCur + (hpfTarget - hpfCur) * aHpf => hpfCur;
        setHPF(hpfCur);

        masterGain + (masterTarget - masterGain) * aMaster => masterGain;
        masterGain * volume * 1.14 => float mg;
        mg => masterL.gain; mg => masterR.gain;

        1::ms => now;
    }
}
spork ~ control();

// ============ STATE FILE READER ============
fun void applyEnergy() {
    pendEnergy => energy;
    if(energy > 3) 3 => energy;
    if(energy < 0) 0 => energy;
    0 => pendFlag;
    if(energy >= 2) {
        0.12 => stabG.gain;
    } else {
        0.0 => reeseLvl;
        0.0 => padAmpTarget;
        0.0 => stabG.gain;
    }
}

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
            newSeed % 2 => variant;
            seed % progs.cap() => progIdx;
            -1 => phraseBar; // the advance below lands it on bar 0
            0 => chordIdx;
            0 => phraseRepeat;
            for(0 => int ci; ci < 4; ci++) -1 => chordSub[ci];
            progs[progIdx][0] => chordRoot;
            0 => motifVarOff; scales[scaleType].cap() => scaleLen;
            generateMotif();
        }

        if(newTs != lastEventTs && newTs > 0) {
            newTs => lastEventTs;

            if(transition == 0 && energy >= 1 && newEnergy == 0) {
                4 => transition; 2 => transitionBars;
            }

            newEnergy => pendEnergy; 1 => pendFlag;
            0 => barsSinceEvent;

            // Coming back from silence? Dramatic DnB intro
            if(masterTarget < 0.01 && newEnergy >= 2) {
                if(Math.random2(0, 1) == 0) {
                    1 => introActive;
                    0 => introBar;
                    if(Math.random2(0, 1) == 0) 2 => introLen;
                    else 4 => introLen;
                    2000.0 => hpfCur; 2000.0 => hpfTarget;
                    setHPF(hpfCur);
                }
            }

            1.0 => masterTarget;
        }

        // Rises and falls land on the next 4-bar boundary; from silence they land at once
        if(pendFlag && (phraseBar % 4 == 3 || energy == 0 || pendEnergy == 0)) applyEnergy();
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
    nf.write("genre dnb\n");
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
while(true) {
    stepCount % 16 => int s;
    if(s == 1) writeNow(); // after the bar boundary settled
    stepDur => dur thisStepDur;
    if(s % 2 == 0) stepDur * 2.0 * swingAmt => thisStepDur;
    else stepDur * 2.0 * (1.0 - swingAmt) => thisStepDur;

    if(s == 0) {
        readState();
        FileIO vf;
        if(vf.open(volumePath, FileIO.READ)) {
            Std.atoi(vf.readLine()) => int vol;
            vf.close();
            if(vol >= 0 && vol <= 100) vol / 100.0 => volume;
        }
        barsSinceEvent + 1 => barsSinceEvent;

        if(transition > 0) {
            transitionBars - 1 => transitionBars;
            if(transitionBars <= 0) 0 => transition;
        }

        // Advance chord progression
        phraseBar + 1 => phraseBar;
        if(phraseBar >= 16) {
            0 => phraseBar;
            phraseRepeat + 1 => phraseRepeat;
            phraseRepeat % 2 => motifVarOff;
            if(motifGenerated) generateMotif();
            for(0 => int ci; ci < 4; ci++) -1 => chordSub[ci];
            if(phraseRepeat % 3 == 2 && energy >= 2) {
                (seed * 13 + phraseRepeat) % 4 => int subIdx;
                // One degree up; skipped when it would not be a real triad
                wrap(progs[progIdx][subIdx] + 1, 7) => int cand;
                if(chordReal(cand)) cand => chordSub[subIdx];
            }
        }
        phraseBar / 4 => chordIdx;
        if(chordIdx >= progs[progIdx].cap()) 0 => chordIdx;
        chordIdx => int ci2;
        if(formIdx == 4) (chordIdx + 2) % 4 => ci2;
        progs[progIdx][ci2] => int root;
        if(chordSub[ci2] >= 0) chordSub[ci2] => root;
        if(!chordReal(root)) 6 => root; // ii is diminished in minor: bVII instead
        setChord(root);
        updateLeadRoot();

        // Energy decay
        if(barsSinceEvent > 6 && energy > 0 && transition == 0 && phraseBar % 4 == 0) {
            energy - 1 => energy;
            0 => barsSinceEvent;
            if(energy < 2) {
                0.0 => reeseLvl;
                0.0 => padAmpTarget;
                0.0 => stabG.gain;
            }
            if(energy < 1) {
                0.0 => ldAmpTarget;
            }
        }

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
                0 => introActive;
                20.0 => hpfTarget;
                rvMixBase => rvMixCur; 0.0 => rvAddCur; applyRv();
                ldFbBase => ldFbCur; ldOutBase => ldOutCur; applyLd();
            } else {
                0.16 => rvMixCur; 0.07 => rvAddCur; applyRv();
                0.50 => ldFbCur; 0.45 => ldOutCur; applyLd();
            }
        }

        // ---- FX: occasional tension/release (2 in 5 phrases) ----
        if(fxType == 0 && energy >= 2 && motifGenerated && phraseBar == 12 && formIdx != 3 && transition == 0 && !introActive) {
            (seed * 7 + stepCount / 320) % 5 => int fxRoll;
            if(fxRoll <= 1) {
                (seed / 3 + phraseRepeat) % 3 + 1 => fxType;
                0 => fxBar;
                4 => fxLen;
            }
        }
        if(fxType > 0) {
            fxBar + 1 => fxBar;
            if(fxBar > fxLen) { 0 => fxType; 0 => fxBar; }
        }
        if(fxType == 0 && !introActive) {
            if(rvMixCur > rvMixBase * 1.05) rvMixCur * 0.95 + rvMixBase * 0.05 => rvMixCur;
            if(rvAddCur > 0.01) rvAddCur * 0.95 => rvAddCur;
            if(ldFbCur > ldFbBase + 0.01) ldFbCur * 0.95 + ldFbBase * 0.05 => ldFbCur;
            if(ldOutCur > ldOutBase * 1.02) ldOutCur * 0.95 + ldOutBase * 0.05 => ldOutCur;
            applyRv(); applyLd();
        }
    }

    // ---- continuous FX targets, updated every step so the glide stays smooth ----
    if(introActive && introBar >= 1 && introBar <= introLen) {
        ((introBar - 1) $ float + s / 16.0) / introLen => float p;
        2000.0 * (1.0 - p) * (1.0 - p) + 20.0 => hpfTarget;
    } else if(fxType == 1) {
        ((fxBar - 1) $ float + s / 16.0) / fxLen => float p;
        20.0 + p * p * 1500.0 => hpfTarget;
    } else {
        20.0 => hpfTarget;
    }
    if(fxType == 2) {
        ((fxBar - 1) $ float + s / 16.0) / fxLen => float p;
        rvMixBase + p * 0.06 => rvMixCur;
        p * 0.12 => rvAddCur;
        applyRv();
    } else if(fxType == 3) {
        ((fxBar - 1) $ float + s / 16.0) / fxLen => float p;
        ldFbBase + p * 0.25 => ldFbCur;
        ldOutBase + p * 0.20 => ldOutCur;
        applyLd();
    }

    // ---- DRUM LEVEL: 1 tops only, 2 full, 3 build ----
    2 => int drumLevel;
    if(energy >= 2 && motifGenerated) drumLvl[phraseBar] => drumLevel;
    variant => int curVar;
    if(phraseBar / 4 == 3) 1 - variant => curVar;
    0 => int kickMuted;
    if(transition == 4) {
        1 => kickMuted;
        0.0 => padAmpTarget;
        200.0 => reeseFiltTarget;
    }
    if(drumLevel != 2 && !(drumLevel == 4 && s == 0)) 1 => kickMuted;
    (drumLevel == 3) => int build;

    if(s == 0 && energy >= 2 && motifGenerated && phraseBar == 0 && (formIdx == 0 || formIdx == 3 || formIdx == 4)) {
        playCrash(0.9);
        if(formIdx == 4) { 0.18 => impactAmp; 50.0 => impactOsc.freq; }
    }
    if(build) {
        ((phraseBar - 12) * 16 + s) $ float / 64.0 => float rp;
        0.015 + 0.10 * rp => riserG.gain;
        500.0 + 7500.0 * rp * rp => riserFreqTarget;
    } else {
        0.0 => riserG.gain;
    }

    // ---- KICK ----
    if(!kickMuted) {
        0 => int kHit;
        if(curVar == 0 && kPatA[energy][s]) 1 => kHit;
        if(curVar == 1 && kPatB[energy][s]) 1 => kHit;
        if(kHit) playKick(0.5 + 0.5 * (kickVel[s] + jitter(seed * 7919 + stepCount * 31 + 1)));
    }

    // ---- SNARE (main + ghost) ----
    0 => int snHit;
    if(drumLevel == 4) {
        if(s == 8) snareHit(0.34 + 0.12 * snVel[s], 0);
    } else if(drumLevel == 2) {
        if(curVar == 0 && snPatA[energy][s]) 1 => snHit;
        if(curVar == 1 && snPatB[energy][s]) 1 => snHit;
        if(snHit) {
            if(s == 4 || s == 12) snareHit(0.34 + 0.12 * snVel[s], 0);
            else snareHit(0.18 + 0.10 * snVel[s], 1);
        } else if(snGhost[energy][s]) {
            snareHit(0.15, 1);
        }
    }

    // ---- HATS AND TOPS ----
    Math.min(1.0, Math.max(0.0, hatVel[s] + jitter(seed * 7919 + stepCount * 31 + 2))) => float hv;
    if(drumLevel >= 1) {
        if(chPat[energy][s]) hatHit(0.04 + 0.10 * hv);
        if(ohPat[energy][s]) openHit(0.04 + 0.07 * hv);
        if(energy >= 3) {
            (0.55 + 0.45 * (s % 2)) + jitter(seed * 7919 + stepCount * 31 + 3) => float sv;
            sv * 0.125 => shG.gain;
            Math.random2f(6500.0, 7800.0) => shBP.freq;
            shEnv.keyOn();
            if(s % 4 == 2) {
                0.075 + 0.025 * hv => rdG.gain;
                rdEnv.keyOn();
            }
        }
    }

    // ---- DRUM MICRO-VARIATION ----
    if(energy >= 2 && drumLevel == 2) {
        (seed + phraseBar * 7) % 8 => int drumVar;
        if(drumVar < 3 && s == 9 && !chPat[energy][s]) hatHit(0.035);
        if(drumVar >= 5 && s == 7 && !snGhost[energy][s] && !snHit) snareHit(0.13, 1);
    }

    // ---- FILLS: 8ths, 16ths then 32nds with rising velocity ----
    0 => int rollRate;
    0.0 => float rollVel;
    if(build) {
        phraseBar - 12 => int bb;
        if(bb < 2) 1 => rollRate; else if(bb == 2) 2 => rollRate; else 3 => rollRate;
        0.08 + 0.34 * ((bb * 16 + s) $ float / 64.0) => rollVel;
    } else if(drumFill == 2 && drumLevel == 2 && s >= 4) {
        1 => rollRate;
        if(s >= 8) 2 => rollRate;
        if(s >= 12) 3 => rollRate;
        0.12 + (s $ float) / 16.0 * 0.30 => rollVel;
    }
    if(rollRate >= 1 && s % 2 == 0 && !snHit && !snGhost[energy][s]) snareHit(rollVel, 1);
    if(rollRate >= 2 && s % 2 == 1 && !snHit && !snGhost[energy][s]) snareHit(rollVel, 1);
    if(rollRate >= 3) spork ~ lateSnare(thisStepDur * 0.5, rollVel);
    if(drumFill == 2 && drumLevel == 2) {
        if(s >= 8 && !chPat[energy][s]) hatHit(0.04 + (s $ float) / 16.0 * 0.08);
        if(s == 10 || s == 14) playKick(0.5);
    } else if(drumFill == 1 && drumLevel == 2) {
        if(s >= 12 && s % 2 == 0 && !snHit && !snGhost[energy][s]) snareHit(0.15, 1);
    }

    // ---- ARRANGEMENT ----
    0 => int arrLevel;
    if(motifGenerated) arrangement[phraseBar] => arrLevel;
    if(energy < 2) { if(arrLevel > 1) 1 => arrLevel; }

    // ---- SUB BASS ----
    if(bassHold > 0) {
        bassHold - 1 => bassHold;
        if(bassHold == 0) subEnv.keyOff();
    }
    if(reeseHold > 0) {
        reeseHold - 1 => reeseHold;
        if(reeseHold == 0) reeseEnv.keyOff();
    }
    if(transition != 4 && energy >= 1 && arrLevel >= 1 && motifGenerated) {
        0.15 => subAmpTarget;
        if(energy >= 2 && arrLevel >= 2) 0.09 => reeseLvl; else 0.0 => reeseLvl;
        bassLine[phraseStep % PHRASE_LEN] => int bDeg;
        if(bDeg != REST) {
            // Sub root in E1..D#2 (41-78 Hz)
            fold(key + hsd(chordRoot), 28) => int bRoot;
            chordNote(bDeg, 28) => int bm;
            if(bm > bRoot + 7) bm - 12 => bm;
            if(bm < 28) bm + 12 => bm;
            Std.mtof(bm) => subOsc.freq;
            gapAfter(bassLine, phraseStep % PHRASE_LEN) - 1 => bassHold;
            if(bassHold > 6) 6 => bassHold;
            if(!isCT(bDeg) && bassHold > 2) 2 => bassHold;
            if(bassHold < 1) 1 => bassHold;
            subEnv.keyOn();
        }
        hookLine[phraseStep % PHRASE_LEN] => int hDeg;
        if(hDeg != REST && energy >= 2 && arrLevel >= 2) {
            chordNote(hDeg, 43) => int hm;
            if(hm > 58) hm - 12 => hm;
            Std.mtof(hm) => reeseFreqT;
            if(reeseCur < 0.01) reeseFreqT => reeseFreqCur;
            700.0 + Math.random2f(0.0, 900.0) => reeseFiltTarget;
            gapAfter(hookLine, phraseStep % PHRASE_LEN) - 1 => reeseHold;
            if(reeseHold > 3) 3 => reeseHold;
            if(reeseHold < 1) 1 => reeseHold;
            reeseEnv.keyOn();
        }
    } else {
        0.0 => subAmpTarget;
        0.0 => reeseLvl;
    }

    // ---- PAD ----
    if(transition != 4 && s == 0 && arrLevel >= 2) {
        Std.mtof(fold(chordNote(0, 0), 55)) => float p1;
        Std.mtof(fold(chordNote(2, 0), 55)) => float p2;
        Std.mtof(fold(chordNote(4, 0), 55)) => float p3;
        p1 * 0.997 => pad1a.freq; p1 * 1.003 => padBaseB[0];
        p2 * 0.997 => pad2a.freq; p2 * 1.003 => padBaseB[1];
        p3 * 0.998 => pad3a.freq; p3 * 1.002 => padBaseB[2];
        phraseBar % 4 => int barInChord;
        if(barInChord < 2) 0.04 => padAmpTarget;
        else if(barInChord == 2) 0.08 => padAmpTarget;
        else 0.03 => padAmpTarget;
        if(energy >= 3) padAmpTarget * 1.3 => padAmpTarget;
        1000.0 + barInChord * 150.0 => padFiltTarget;
    } else if(arrLevel < 2) {
        0.0 => padAmpTarget;
    }

    // ---- LEAD (4-bar motif) ----
    if(ldHold > 0) {
        ldHold - 1 => ldHold;
        if(ldHold == 0) ldEnv.keyOff();
    }
    if(transition != 4 && motifGenerated && arrLevel >= 3) {
        0.16 => ldAmpTarget;
        phraseStep % PHRASE_LEN => int ps;
        motif[ps] => int deg;
        phraseBar / 4 => int motifRep;
        0 => int jump;
        if(motifRep == 1 && deg != REST && ps >= 16 && ps < 48 &&
           (seed + ps + phraseRepeat * 3) % 5 == 0) REST => deg;
        if(motifRep == 2 && ps == peakStep && phraseRepeat % 2 == 0) 1 => jump;
        if(motifRep == 3 && deg == REST && ps < PHRASE_LEN - 1) {
            if(motif[ps + 1] != REST && (seed + phraseRepeat * 5 + ps) % 3 == 0) motif[ps + 1] - 1 => deg;
        }
        if(deg != REST) {
            leadRoot + hsd(chordRoot + deg) - hsd(chordRoot) => int lm;
            if(lastLm > 0 && stepCount - lastLmT <= 16 && iabs(lm - lastLm) > 7) {
                if(lm > lastLm && lm - 12 >= 48) lm - 12 => lm;
                else if(lm < lastLm && lm + 12 <= 86) lm + 12 => lm;
            }
            lm => lastLm; stepCount => lastLmT;
            if(jump && lm + 12 <= 86) lm + 12 => lm;
            Std.mtof(lm) => ldCarr.freq;
            ldCarr.freq() * 1.5 => ldMod.freq;
            60.0 + Math.random2f(0.0, 80.0) => ldModDepth;
            1500.0 + Math.random2f(0.0, 600.0) => ldFiltRange;
            1.0 => ldFiltEnv;
            ps % 16 => int localStep;
            0.025 => float ldVel;
            if(localStep % 4 == 0) 0.045 => ldVel;
            else if(localStep % 2 == 0) 0.035 => ldVel;
            if(ps >= 32 && ps < 48) ldVel * 1.2 => ldVel;
            if(ps >= 48) ldVel * 0.7 => ldVel;
            ldVel * 12.0 => ldCarr.gain;
            ldEnv.keyOn();
            2 => ldHold;
        }
    } else if(arrLevel < 3) {
        0.0 => ldAmpTarget;
    }

    // Advance phrase step (shared by bass + lead)
    if(motifGenerated) {
        phraseStep + 1 => phraseStep;
        if(phraseStep >= PHRASE_LEN) 0 => phraseStep;
    }

    // ---- STAB: answers the pad on the 2nd and 4th bar of each chord ----
    if(energy >= 2 && transition == 0 && arrLevel >= 2 && phraseBar % 2 == 1) {
        if(s == 2 || s == 10 || (energy >= 3 && s == 7)) {
            Std.mtof(fold(chordNote(0, 0), 62)) => stab1.freq;
            Std.mtof(fold(chordNote(2, 0), 62)) => stab2.freq;
            Std.mtof(fold(chordNote(4, 0), 62)) => stab3.freq;
            2500.0 => stabFilt.freq;
            stabEnv.keyOn();
        }
    }

    // ---- SWING TIMING ----
    thisStepDur => now;

    stepCount + 1 => stepCount;
}
