// reggae.ck - Beatpilot Reggae Engine
// One-drop, rockers and steppers drums, skank on 2 and 4, organ bubble, a bass line that leads.
// The form runs riddim, melody, answered melody, version and a return, then repeats.
// Reads state from <run dir>/state (see lib/paths.sh), written by the adapters or the mod.
// Energy (0-3) controls layer density.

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

me.dir() + "/../samples/reggae/" => string smpDir;
0 => int useSamples;

// ============ CLOCK ============
75.0 => float BPM;
(60.0 / BPM / 4.0)::second => dur stepDur;
0.60 => float swingAmt;

// ============ STATE ============
0 => int energy;
0 => int pendingEnergy;
0 => int energyPending;
0 => int key;
0 => int scaleType;
0 => int seed;
0 => int lastEventTs;
0 => int stepCount;
0 => int barsSinceEvent;
0.0 => float masterGain;
0.0 => float masterTarget;
0.8 => float volume;
0.82 => float MIX_TRIM;
0 => int drumFill;

// ============ FX STATE ============
0 => int fxType;  // 0=none, 1=hpf_sweep, 2=reverb_wash, 3=delay_swell
0 => int fxBar;
0 => int fxLen;

// ============ INTRO STATE ============
0 => int introActive;
0 => int introBar;
0 => int introLen;

// ============ PHRASE / HARMONY ============
// One chord per bar; a progression is a 4-bar cycle, four cycles to a 16-bar pass.
// Degrees are 0-based in a seven-note mode, so every chord is a real triad.
[[[0, 3, 4, 3], [0, 5, 3, 4], [0, 4, 5, 3], [0, 3, 1, 4]],   // major
 [[0, 6, 3, 0], [0, 3, 0, 6], [0, 6, 3, 4], [0, 1, 3, 6]],   // mixolydian
 [[0, 3, 0, 3], [0, 6, 3, 0], [0, 3, 6, 4], [0, 2, 3, 4]],   // dorian
 [[0, 3, 4, 0], [0, 5, 6, 0], [0, 6, 5, 6], [0, 3, 6, 5]]]   // natural minor
 @=> int allProgs[][][];
[[0, 3, 4, 3], [0, 5, 3, 4], [0, 4, 5, 3], [0, 3, 1, 4]] @=> int progs[][];
-99 => int REST;
0 => int progIdx;
0 => int chordIdx;
0 => int chordRoot;
0 => int phraseBar;
0 => int phraseRepeat;
int chordSub[4];

64 => int PHRASE_LEN;
int motif[64];
int bassLine[64];
int hornLine[64];
int delayThrow[64];
0 => int motifGenerated;
0 => int phraseStep;
0 => int peakStep;
int noteSteps[64];
0 => int noteCount;

// Form: 0 riddim, 1 melody, 2 answered melody, 3 version, 4 return.
// arrangement: 0=minimal, 1=bass, 2=bass+organ+skank, 3=bass+organ+skank+lead.
// drumArr: 0=out, 1=tops, 2=kick and rim, 3=full.
int arrangement[16];
int drumArr[16];
0 => int passType;
0 => int passStop;
0 => int stopBar;
0 => int arrLevelG;

// ============ SCALES ============
[[0,2,4,5,7,9,11], [0,2,4,5,7,9,10], [0,2,3,5,7,9,10], [0,2,3,5,7,8,10]] @=> int scales[][];

// ============ MASTER BUS ============
Gain masterL => HPF hpfL => Dyno limL => dac.left;
Gain masterR => HPF hpfR => Dyno limR => dac.right;
20.0 => hpfL.freq; 0.7 => hpfL.Q;
20.0 => hpfR.freq; 0.7 => hpfR.Q;
limL.limit(); limR.limit();
0.7 => limL.thresh; 0.7 => limR.thresh;
5::ms => limL.attackTime; 5::ms => limR.attackTime;
100::ms => limL.releaseTime; 100::ms => limR.releaseTime;
0.0 => masterL.gain;
0.0 => masterR.gain;
20.0 => float hpfCur;
20.0 => float hpfTarget;

fun void setHPF(float f) {
    f => hpfL.freq;
    f => hpfR.freq;
}

// ============ REVERB (send bus, high-passed; wet tapped outside the loops) ============
Gain rvIn => HPF rvHP;
220.0 => rvHP.freq; 0.7 => rvHP.Q;
DelayL rv[4]; LPF rvF[4]; Gain rvFb[4];
Gain rvMixL => masterL;
Gain rvMixR => masterR;
[0.1573, 0.2531, 0.3347, 0.4219] @=> float rvTime[];
[3400.0, 3000.0, 2800.0, 2500.0] @=> float rvLP[];
[0.45, 0.42, 0.38, 0.35] @=> float rvFbBase[];
0.65 => float RV_MIX;
for(0 => int i; i < 4; i++) {
    rvHP => rv[i];
    rvTime[i]::second => rv[i].max;
    rvTime[i]::second => rv[i].delay;
    rvLP[i] => rvF[i].freq;
    rvFbBase[i] => rvFb[i].gain;
    rv[i] => rvF[i] => rvFb[i];
}
rvFb[0] => rv[2]; rvFb[1] => rv[3]; rvFb[2] => rv[0]; rvFb[3] => rv[1];
rv[0] => rvMixL; rv[2] => rvMixL;
rv[1] => rvMixR; rv[3] => rvMixR;
RV_MIX => rvMixL.gain; RV_MIX => rvMixR.gain;
RV_MIX => float rvMixTarget;
1.0 => float rvFbScale;
1.0 => float rvFbScaleTarget;
0.0004 => float fxCoef;
0 => int dropBars;

// ============ LEAD DELAY (ping-pong, dotted eighth per side) ============
Gain delaySend => DelayL dlyL => Gain dlyWetL => masterL;
DelayL dlyR => Gain dlyWetR => masterR;
(stepDur * 3) => dlyL.max => dlyL.delay;
(stepDur * 3) => dlyR.max => dlyR.delay;
dlyL => LPF dlyLP1 => HPF dlyHP1 => Gain dlyFbL => dlyR;
dlyR => LPF dlyLP2 => HPF dlyHP2 => Gain dlyFbR => dlyL;
2200.0 => dlyLP1.freq; 2200.0 => dlyLP2.freq;
250.0 => dlyHP1.freq; 250.0 => dlyHP2.freq;
0.5 => float DLY_FB;
0.35 => float DLY_WET;
DLY_FB => dlyFbL.gain; DLY_FB => dlyFbR.gain;
DLY_WET => dlyWetL.gain; DLY_WET => dlyWetR.gain;
DLY_WET => float dlyWetTarget;
DLY_FB => float dlyFbTarget;

// ============ SAMPLE BUFFERS ============
SndBuf smpKick => ADSR smpKickEnv => Gain smpKickG => Pan2 kickPan;
smpKickEnv.set(1::ms, 140::ms, 0.0, 20::ms);
SndBuf smpRimshot => Gain smpRimshotG => Gain snrBus;
SndBuf smpSnare => ADSR smpSnareEnv => Gain smpSnareG => snrBus;
smpSnareEnv.set(1::ms, 130::ms, 0.0, 20::ms);
SndBuf smpHat => Gain smpHatG => Pan2 hatPan;
SndBuf smpHatOpen => ADSR smpHatOpenEnv => Gain smpHatOpenG => hatPan;
smpHatOpenEnv.set(1::ms, 250::ms, 0.0, 30::ms);
SndBuf smpShaker => ADSR smpShEnv => Gain smpShakerG => Pan2 shPan;
smpShEnv.set(1::ms, 110::ms, 0.0, 15::ms);
SndBuf smpTamb => ADSR smpTbEnv => Gain smpTambG => Pan2 tbPan;
smpTbEnv.set(1::ms, 200::ms, 0.0, 30::ms);
SndBuf smpCow => ADSR smpCbEnv => Gain smpCowG => Pan2 cbPan;
smpCbEnv.set(1::ms, 220::ms, 0.0, 30::ms);
kickPan.left => masterL; kickPan.right => masterR;
hatPan.left => masterL; hatPan.right => masterR;
shPan.left => masterL; shPan.right => masterR;
tbPan.left => masterL; tbPan.right => masterR;
cbPan.left => masterL; cbPan.right => masterR;
0.5 => hatPan.pan; -0.55 => shPan.pan; 0.7 => tbPan.pan; -0.35 => cbPan.pan;
0.0 => smpKickG.gain; 0.0 => smpRimshotG.gain; 0.0 => smpSnareG.gain;
0.0 => smpHatG.gain; 0.0 => smpHatOpenG.gain;
0.0 => smpShakerG.gain; 0.0 => smpTambG.gain; 0.0 => smpCowG.gain;

6.6 => float SMP_KICK;
2.7 => float SMP_RIM;
5.3 => float SMP_HAT;
1.5 => float SMP_OHAT;
2.6 => float SMP_SNARE;
1.6 => float SMP_SHAKER;
3.0 => float SMP_TAMB;
6.0 => float SMP_COW;
1.0 => float SYN_RIM;
0.12 => float SYN_HAT;
0.06 => float SYN_OHAT;
0.55 => float SYN_SNARE;

FileIO smpTest;
if(smpTest.open(smpDir + "kick.wav", FileIO.READ)) {
    smpTest.close();
    smpKick.read(smpDir + "kick.wav");
    smpRimshot.read(smpDir + "rimshot.wav");
    smpSnare.read(smpDir + "snare.wav");
    smpHat.read(smpDir + "hat_closed.wav");
    smpHatOpen.read(smpDir + "hat_open.wav");
    smpShaker.read(smpDir + "shaker.wav");
    smpTamb.read(smpDir + "tambourine.wav");
    smpCow.read(smpDir + "cowbell.wav");
    smpKick.samples() => smpKick.pos;
    smpRimshot.samples() => smpRimshot.pos;
    smpSnare.samples() => smpSnare.pos;
    smpHat.samples() => smpHat.pos;
    smpHatOpen.samples() => smpHatOpen.pos;
    smpShaker.samples() => smpShaker.pos;
    smpTamb.samples() => smpTamb.pos;
    smpCow.samples() => smpCow.pos;
    1 => useSamples;
    <<< "Beatpilot [reggae]: samples loaded" >>>;
} else {
    <<< "Beatpilot [reggae]: no samples found, using synthesis" >>>;
}

// ============ KICK ============
SinOsc kickOsc => Gain kickEnvG => LPF kickLPF => Gain kickG => kickPan;
0.0 => kickEnvG.gain;
400.0 => kickLPF.freq;
0.4 => kickG.gain;
Noise kickClick => BPF kickClickBP => ADSR kickClickEnv => kickG;
2500.0 => kickClickBP.freq; 1.2 => kickClickBP.Q;
kickClickEnv.set(0.3::ms, 12::ms, 0.0, 5::ms);
0.2 => kickClick.gain;
0 => int kickGen;

// 0 soft one-drop, 1 one-drop, 2 rockers, 3 steppers
[[0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0],
 [1,0,0,0,0,0,0,0,1,0,0,0,0,0,1,0],
 [1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0]] @=> int kPat[][];
[0.6, 0.0, 0.0, 0.0, 0.5, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.55, 0.0, 0.5, 0.0] @=> float kickVel[];
[0.3, 0.2, 0.8, 0.3, 0.3, 0.2, 0.9, 0.3, 0.3, 0.2, 0.8, 0.3, 0.3, 0.2, 0.9, 0.4] @=> float hatVel[];
[0.0, 0.0, 0.0, 0.0, 0.35, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.4, 0.0, 0.5, 0.0] @=> float snrVel[];

// ============ HATS ============
Noise chN => HPF chHP => ADSR chEnv => Gain chG => hatPan;
7000.0 => chHP.freq;
chEnv.set(0.3::ms, 30::ms, 0.0, 8::ms);
0.0 => chG.gain;

[[0,0,0,0,0,0,1,0,0,0,0,0,0,0,1,0],
 [0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0],
 [1,0,1,0,1,0,1,0,1,0,1,0,1,0,1,0],
 [1,0,1,1,1,0,1,0,1,0,1,1,1,0,1,1]] @=> int chPat[][];

Noise ohN => BPF ohBP => ADSR ohEnv => Gain ohG => hatPan;
8000.0 => ohBP.freq; 1.2 => ohBP.Q;
ohEnv.set(1::ms, 180::ms, 0.02, 120::ms);
0.0 => ohG.gain;

[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1],
 [0,0,0,0,0,0,1,0,0,0,0,0,0,0,1,0]] @=> int ohPat[][];

// shaker (sixteenths), tambourine (backbeat), cowbell (sparse)
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,1,0,1,0,1,0,1,0,1,0,1,0,1,0,1],
 [1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1]] @=> int shPat[][];
[0.5, 0.35, 0.7, 0.35, 0.5, 0.35, 0.7, 0.35, 0.5, 0.35, 0.7, 0.35, 0.5, 0.35, 0.7, 0.45] @=> float shVel[];
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,1]] @=> int tbPat[][];
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,1,0,0,0,0,0,0,0,1,0]] @=> int cbPat[][];

// ============ RIMSHOT AND SNARE ============
Noise snrN => BPF snrBP => ADSR snrEnv => Gain snrG => snrBus;
1800.0 => snrBP.freq; 2.5 => snrBP.Q;
snrEnv.set(0.3::ms, 45::ms, 0.0, 15::ms);
0.0 => snrG.gain;
Noise snareN => BPF snareBP => ADSR snareEnv => Gain snareG => snrBus;
900.0 => snareBP.freq; 0.9 => snareBP.Q;
snareEnv.set(0.5::ms, 90::ms, 0.0, 25::ms);
0.0 => snareG.gain;
snrBus => Pan2 snrPan;
snrPan.left => masterL; snrPan.right => masterR;
snrBus => Gain snrToRv => rvIn;
0.35 => snrToRv.gain;
snrBus => Gain snrToDelay => delaySend;
0.0 => snrToDelay.gain;

[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0],
 [0,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0],
 [0,0,0,0,0,0,0,0,1,0,0,0,0,0,1,0]] @=> int snrPat[][];

// ============ BASS ============
TriOsc bassOsc1 => LPF bassF => ADSR bassEnv => Gain bassG => Pan2 bassPan;
TriOsc bassOsc2 => bassF;
SinOsc bassSub => bassEnv;
bassPan.left => masterL; bassPan.right => masterR;
0.4 => bassOsc1.gain; 0.35 => bassOsc2.gain; 0.35 => bassSub.gain;
400.0 => bassF.freq; 0.8 => bassF.Q;
bassEnv.set(6::ms, 350::ms, 0.6, 90::ms);
0.22 => bassG.gain;
0 => int bassHold;
400.0 => float bassFiltTarget;
0.0 => float bassDriftPhase;

// ============ MELODICA LEAD (reed through a band-pass, breath chiff, delayed vibrato) ============
PulseOsc ldP1 => BPF ldF => ADSR ldEnv => Gain ldDry => Pan2 ldPan;
PulseOsc ldP2 => ldF;
SawOsc ldS => ldF;
SinOsc ldSn => ldF;
Noise ldBr => BPF ldBrBP => ADSR ldBrEnv => ldDry;
ldPan.left => masterL; ldPan.right => masterR;
0.35 => ldP1.width; 0.42 => ldP2.width;
0.22 => ldP1.gain; 0.2 => ldP2.gain; 0.1 => ldS.gain; 0.25 => ldSn.gain;
1200.0 => ldF.freq; 1.1 => ldF.Q;
ldEnv.set(28::ms, 300::ms, 0.6, 240::ms);
2600.0 => ldBrBP.freq; 1.5 => ldBrBP.Q;
ldBrEnv.set(2::ms, 55::ms, 0.0, 20::ms);
0.35 => ldBr.gain;
0 => int ldHold;
0.0 => ldDry.gain;
1200.0 => float ldFiltTarget;
0.0 => float ldAmpTarget;
0.0 => float ldAmpCurrent;
440.0 => float ldBase;
0.0 => float ldT;
ldDry => Gain ldToDelay => delaySend;
0.0 => ldToDelay.gain;
ldDry => Gain ldToRv => rvIn;
0.3 => ldToRv.gain;

// ============ HORN (answers the melodica) ============
SawOsc hnA => LPF hnF => ADSR hnEnv => Gain hnG => Pan2 hnPan;
SawOsc hnB => hnF;
hnPan.left => masterL; hnPan.right => masterR;
-0.25 => hnPan.pan;
0.4 => hnA.gain; 0.35 => hnB.gain;
1700.0 => hnF.freq; 0.9 => hnF.Q;
hnEnv.set(14::ms, 140::ms, 0.5, 90::ms);
0.0 => hnG.gain;
0 => int hnHold;
hnG => Gain hnToRv => rvIn;
0.35 => hnToRv.gain;
hnG => Gain hnToDelay => delaySend;
0.25 => hnToDelay.gain;

// ============ ORGAN (drawbars, key click, Leslie, bubble) ============
TriOsc orgA1 => LPF orgFL => ADSR orgEnvL => Gain orgHitL => Gain orgGL => Pan2 orgPanL;
SinOsc orgA2 => orgFL;
SinOsc orgAOct => orgFL;
SinOsc orgA5 => orgFL;
TriOsc orgB1 => LPF orgFR => ADSR orgEnvR => Gain orgHitR => Gain orgGR => Pan2 orgPanR;
SinOsc orgB2 => orgFR;
SinOsc orgB4 => orgFR;
orgPanL.left => masterL; orgPanL.right => masterR;
orgPanR.left => masterL; orgPanR.right => masterR;
0.35 => orgPanL.pan; 0.85 => orgPanR.pan;
0.25 => orgA1.gain; 0.15 => orgA2.gain; 0.12 => orgAOct.gain; 0.09 => orgA5.gain;
0.25 => orgB1.gain; 0.15 => orgB2.gain; 0.08 => orgB4.gain;
900.0 => orgFL.freq; 0.9 => orgFL.Q;
900.0 => orgFR.freq; 0.9 => orgFR.Q;
orgEnvL.set(3::ms, 110::ms, 0.3, 45::ms);
orgEnvR.set(3::ms, 110::ms, 0.3, 45::ms);
Noise orgClickN => BPF orgClickBP => ADSR orgClickEnv => Gain orgClickG => Pan2 orgClickPan;
2800.0 => orgClickBP.freq; 1.2 => orgClickBP.Q;
orgClickEnv.set(0.5::ms, 7::ms, 0.0, 2::ms);
0.06 => orgClickG.gain;
0.5 => orgClickPan.pan;
orgClickPan.left => masterL; orgClickPan.right => masterR;
orgGL => Gain orgToRv => rvIn;
orgGR => orgToRv;
0.4 => orgToRv.gain;
0 => int orgGate;
0.0 => orgGL.gain; 0.0 => orgGR.gain;
0.0 => float padGainTarget;
0.0 => float padGainCur;
900.0 => float padFiltTarget;
0.0 => float padLfoPhase;
0.0 => float lesPhase;
0.8 => float lesRate;
int vo[3];
64 => vo[0]; 67 => vo[1]; 71 => vo[2];
36 => int lastBassRoot;
70 => int lastLeadRoot;
72 => int lastLeadMidi;
36 => int lastBassMidi;

// ============ SKANK GUITAR ============
SawOsc skV[6];
BPF skankBP => ADSR skankChop => HPF skankHP => LPF skankFilt => Gain skankG => Pan2 skankPan;
skankPan.left => masterL; skankPan.right => masterR;
-0.7 => skankPan.pan;
for(0 => int i; i < 6; i++) { skV[i] => skankBP; 0.11 => skV[i].gain; }
Noise skPick => HPF skPickHP => skankChop;
0.05 => skPick.gain; 3000.0 => skPickHP.freq;
1600.0 => skankBP.freq; 0.8 => skankBP.Q;
350.0 => skankHP.freq;
skankChop.set(1::ms, 70::ms, 0.0, 12::ms);
4500.0 => skankFilt.freq; 0.7 => skankFilt.Q;
0 => int skankGate;
SndBuf smpSkank[4];
[2, 5, 3, 10] @=> int skRoot[];
[1, 0, 0, 0] @=> int skMinor[];
[1.0, 1.0, 0.9, 2.1] @=> float skTrim[];
ADSR smpSkankEnv => Gain smpSkankG => skankPan;
smpSkankEnv.set(1::ms, 170::ms, 0.0, 10::ms);
0.0 => smpSkankG.gain;
0 => int useSkankSamples;
skankG => Gain skToRv => rvIn;
smpSkankG => skToRv;
0.4 => skToRv.gain;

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
    <<< "Beatpilot [reggae]: guitar skanks loaded" >>>;
}
0.0 => skankG.gain;

// 1 downstroke, 2 upstroke
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0],
 [0,0,0,0,1,0,2,0,0,0,0,0,1,0,2,0]] @=> int skankPat[][];
[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0],
 [0,0,1,1,0,0,1,1,0,0,1,1,0,0,1,1]] @=> int bubPat[][];

// ============ HELPERS ============
fun int floorDiv(int a, int b) {
    a / b => int q;
    if((a % b != 0) && ((a < 0) != (b < 0))) q - 1 => q;
    return q;
}

fun float jitter(int n) {
    (n * 1103515245 + 12345) & 0x7fffffff => int h;
    return ((h >> 8) % 1001 - 500) / 10000.0;
}

fun int note(int degree, int octave) {
    scales[scaleType] @=> int scl[];
    scl.cap() => int n;
    floorDiv(degree, n) => int oct;
    degree - oct * n => int d;
    key => int k;
    if(k > 6) k - 12 => k;
    return k + octave * 12 + scl[d] + oct * 12;
}

fun int foldR(int m, int lo, int hi) {
    while(m < lo) m + 12 => m;
    while(m > hi) m - 12 => m;
    return m;
}

// Semitone distance of a degree above the chord root, whatever the chord.
fun int ival(int deg) {
    return note(chordRoot + deg, 0) - note(chordRoot, 0);
}

fun int isCT(int deg) {
    deg - floorDiv(deg, 7) * 7 => int pc;
    return pc == 0 || pc == 2 || pc == 4;
}

fun int snapCT(int deg) {
    [0, -1, 1, -2, 2] @=> int tries[];
    for(0 => int i; i < tries.cap(); i++)
        if(isCT(deg + tries[i])) return deg + tries[i];
    return deg;
}

fun int bassCell(int d) {
    if(d < -2) return -2;
    return d;
}

fun int bassStrong(int d) {
    snapCT(d) => int c;
    if(c < -1) return 0;
    return c;
}

fun int bassTop(int ref) {
    if(ref < 0) return -3;
    return 4;
}

fun int isRealTriad(int deg) {
    scales[scaleType] @=> int scl[];
    (scl[(deg + 2) % 7] - scl[deg % 7] + 12) % 12 => int third;
    (scl[(deg + 4) % 7] - scl[deg % 7] + 12) % 12 => int fifth;
    return (third == 3 || third == 4) && fifth == 7;
}

fun int iabs(int a) {
    if(a < 0) return -a;
    return a;
}

fun int nearestOct(int m, int ref) {
    while(m - ref > 6) m - 12 => m;
    while(ref - m > 6) m + 12 => m;
    return m;
}

fun int bassRootFor(int rootDeg) {
    nearestOct(note(rootDeg, 2), lastBassRoot) => int m;
    while(m < 31) m + 12 => m;
    while(m > 42) m - 12 => m;
    return m;
}

// Octave of the lead root that puts the bar's first note nearest the last one played.
fun int leadRootFor(int rootDeg) {
    foldR(note(rootDeg, 5), 60, 71) => int b0;
    0 => int firstDeg;
    (phraseBar % 4) * 16 => int base;
    for(15 => int i; i >= 0; i--) if(motif[base + i] > REST) motif[base + i] => firstDeg;
    1000 => int bestD;
    b0 => int best;
    for(-1 => int k; k <= 1; k++) {
        b0 + 12 * k => int m;
        m + ival(firstDeg) => int first;
        if(m >= 58 && m <= 80 && iabs(first - lastLeadMidi) < bestD) {
            iabs(first - lastLeadMidi) => bestD;
            m => best;
        }
    }
    return best;
}

// Skank/organ voicing: the inversion closest to the previous one.
fun void voiceChord() {
    [[0,1,2],[0,2,1],[1,0,2],[1,2,0],[2,0,1],[2,1,0]] @=> int perms[][];
    int tone[3];
    for(0 => int i; i < 3; i++) note(chordRoot + i * 2, 5) => tone[i];
    1000 => int bestCost;
    0 => int best;
    for(0 => int p; p < 6; p++) {
        0 => int cost;
        for(0 => int j; j < 3; j++)
            iabs(nearestOct(tone[perms[p][j]], vo[j]) - vo[j]) +=> cost;
        if(cost < bestCost) { cost => bestCost; p => best; }
    }
    int nv[3];
    for(0 => int j; j < 3; j++) nearestOct(tone[perms[best][j]], vo[j]) => nv[j];
    for(0 => int j; j < 3; j++) {
        if(nv[j] > 79) 12 -=> nv[j];
        if(nv[j] < 57) 12 +=> nv[j];
        nv[j] => vo[j];
    }
}

fun void setForm() {
    [[0, 1, 2, 3, 4], [0, 1, 3, 2, 4]] @=> int orders[][];
    orders[(seed / 9) % 2][phraseRepeat % 5] => passType;
    if(passType == 2 || passType == 4) 1 => passStop; else 0 => passStop;

    [[1,1,1,1, 2,2,2,2, 3,3,3,3, 2,2,2,2],
     [1,1,1,1, 3,3,3,3, 2,2,2,2, 3,3,3,3],
     [3,3,3,3, 3,3,3,3, 2,2,2,2, 1,1,2,2],
     [2,2,2,2, 3,3,3,3, 1,1,1,1, 3,3,3,3]] @=> int templates[][];
    [1,1,2,2, 2,2,2,2, 2,2,2,2, 2,2,2,2] @=> int riddim[];
    [1,1,2,2, 1,1,2,2, 1,1,2,2, 2,2,2,2] @=> int version[];
    [2,2,3,3, 3,3,3,3, 3,3,3,3, 3,3,3,3] @=> int riddimDrums[];
    [3,3,3,3, 3,3,3,3, 3,3,3,3, 1,1,1,2] @=> int versionDrums[];
    templates[(seed + phraseRepeat) % templates.cap()] @=> int mel[];
    for(0 => int i; i < 16; i++) {
        3 => drumArr[i];
        if(passType == 0) { riddim[i] => arrangement[i]; riddimDrums[i] => drumArr[i]; }
        else if(passType == 1) mel[i] => arrangement[i];
        else if(passType == 3) { version[i] => arrangement[i]; versionDrums[i] => drumArr[i]; }
        else 3 => arrangement[i];
    }
}

fun void generateMotif() {
    seed => int s;
    for(0 => int i; i < PHRASE_LEN; i++) {
        REST => motif[i];
        REST => bassLine[i];
        REST => hornLine[i];
        0 => delayThrow[i];
    }

    int cellDeg[3];
    int cellPos[3];
    [1, 2, -1, 2, 1, -2] @=> int leaps[];
    [-1, 0, 1, -1, 0] @=> int resolves[];
    0 => cellDeg[0];
    leaps[s % leaps.cap()] => cellDeg[1];
    cellDeg[1] + resolves[(s / 7) % resolves.cap()] => cellDeg[2];
    if(cellDeg[2] == cellDeg[1]) {
        if(cellDeg[1] >= 0) cellDeg[1] + 1 => cellDeg[2];
        else cellDeg[1] - 1 => cellDeg[2];
    }
    if(cellDeg[2] == cellDeg[0]) {
        if(cellDeg[1] > 0) cellDeg[1] + 1 => cellDeg[2];
        else cellDeg[1] - 1 => cellDeg[2];
    }

    [[0, 6, 12], [0, 8, 14], [0, 6, 10], [2, 8, 14], [0, 10, 14]] @=> int cellRhythms[][];
    cellRhythms[(s / 11) % cellRhythms.cap()] @=> int cR[];
    cR[0] => cellPos[0]; cR[1] => cellPos[1]; cR[2] => cellPos[2];
    (s / 13) % 3 => int varType;

    // Bar 1: the cell
    for(0 => int i; i < 3; i++) cellDeg[i] => motif[cellPos[i]];
    1 => delayThrow[cellPos[2]];

    // Bar 2: transposed up a 3rd / inverted / retrograde
    for(0 => int i; i < 3; i++) {
        if(varType == 0) cellDeg[i] + 2 => motif[16 + cellPos[i]];
        else if(varType == 1) 0 - cellDeg[i] => motif[16 + cellPos[i]];
        else cellDeg[2 - i] => motif[16 + cellPos[i]];
    }
    1 => delayThrow[16 + cellPos[2]];

    // Bar 3: the cell twice, a 3rd higher then original with an approach note
    cellDeg[0] + 2 => motif[32 + cellPos[0] / 2];
    cellDeg[1] + 2 => motif[32 + cellPos[1] / 2];
    32 + cellPos[1] / 2 => peakStep;
    cellDeg[0] - 1 => motif[32 + 7];
    cellDeg[0] => motif[32 + 8];
    cellDeg[1] => motif[32 + 8 + cellPos[1] / 2];
    if(8 + cellPos[2] / 2 < 16) cellDeg[2] => motif[32 + 8 + cellPos[2] / 2];
    1 => delayThrow[32 + 8];

    // Bar 4: half the cell, then the root
    cellDeg[1] => motif[48 + cellPos[0]];
    0 => motif[56];
    1 => delayThrow[56];

    for(0 => int i; i < PHRASE_LEN; 8 +=> i)
        if(motif[i] > REST) snapCT(motif[i]) => motif[i];

    // Horn answer for bar 3: the cell inverted, a 3rd up
    for(0 => int i; i < 3; i++) {
        2 - cellDeg[i] => int hd;
        32 + cellPos[i] => int hp;
        if(hp % 8 == 0) snapCT(hd) => hd;
        hd => hornLine[hp];
    }

    0 => noteCount;
    for(1 => int i; i < PHRASE_LEN; i++) {
        if(motif[i] > REST && i != 56) { i => noteSteps[noteCount]; noteCount++; }
    }

    // Bass: root on the strong beats, cell intervals as passing tones
    0 => bassLine[0]; bassCell(cellDeg[1]) => bassLine[6]; bassStrong(cellDeg[2]) => bassLine[8]; bassTop(bassLine[8]) => bassLine[14];
    if(varType == 0) {
        0 => bassLine[16]; bassCell(cellDeg[1] + 2) => bassLine[22]; bassStrong(cellDeg[2] + 2) => bassLine[24]; bassTop(bassLine[24]) => bassLine[30];
    } else if(varType == 1) {
        0 => bassLine[16]; bassCell(0 - cellDeg[1]) => bassLine[22]; bassStrong(0 - cellDeg[2]) => bassLine[24]; 0 => bassLine[30];
    } else {
        0 => bassLine[16]; bassCell(cellDeg[2]) => bassLine[22]; bassStrong(cellDeg[1]) => bassLine[24]; bassTop(bassLine[24]) => bassLine[30];
    }
    0 => bassLine[32]; bassCell(cellDeg[1]) => bassLine[35]; bassCell(cellDeg[2]) => bassLine[38];
    4 => bassLine[40];
    if(bassLine[38] < 0) 0 => bassLine[40]; 2 => bassLine[42]; 0 => bassLine[44];
    0 => bassLine[48]; 0 => bassLine[56];

    setForm();
    0 => phraseStep;
    1 => motifGenerated;
}

// ============ SMOOTHERS AND ENVELOPES AT SAMPLE RATE ============
fun void glide() {
    while(true) {
        hpfCur + (hpfTarget - hpfCur) * 0.025 => hpfCur;
        setHPF(hpfCur);

        bassF.freq() + (bassFiltTarget - bassF.freq()) * 0.0017 => bassF.freq;
        if(bassFiltTarget > 120.0) bassFiltTarget * 0.99988 => bassFiltTarget;

        ldF.freq() + (ldFiltTarget - ldF.freq()) * 0.0005 => ldF.freq;
        if(ldFiltTarget > 900.0) ldFiltTarget * 0.99998 => ldFiltTarget;
        ldAmpCurrent + (ldAmpTarget - ldAmpCurrent) * 0.007 => ldAmpCurrent;
        ldAmpCurrent => ldDry.gain;

        0.0015 => float lfoRate;
        if(arrLevelG >= 3) lfoRate * 1.4 => lfoRate;
        if(phraseBar % 4 == 2) lfoRate * 1.3 => lfoRate;
        if(phraseBar >= 12) lfoRate * 0.7 => lfoRate;
        padLfoPhase + lfoRate / 50.0 => padLfoPhase;
        padFiltTarget + Math.sin(padLfoPhase) * 200.0 => float fL;
        padFiltTarget + Math.sin(padLfoPhase + 1.3) * 200.0 => float fR;
        orgFL.freq() + (fL - orgFL.freq()) * 0.00024 => orgFL.freq;
        orgFR.freq() + (fR - orgFR.freq()) * 0.00024 => orgFR.freq;
        if(padFiltTarget > 600.0) padFiltTarget * 0.999996 => padFiltTarget;
        padGainCur + (padGainTarget - padGainCur) * 0.001 => padGainCur;
        // Leslie: slow rotor, fast on the full arrangement at energy 3
        0.8 => float lesTarget;
        if(arrLevelG >= 3 && energy >= 3) 6.0 => lesTarget;
        lesRate + (lesTarget - lesRate) * 0.001 => lesRate;
        lesPhase + 6.2832 * lesRate / 1000.0 => lesPhase;
        Math.sin(lesPhase) * 0.22 => float les;
        padGainCur * (1.0 + les) => orgGL.gain;
        padGainCur * (1.0 - les) => orgGR.gain;

        rvMixL.gain() + (rvMixTarget - rvMixL.gain()) * fxCoef => float rm;
        rm => rvMixL.gain; rm => rvMixR.gain;
        rvFbScale + (rvFbScaleTarget - rvFbScale) * fxCoef => rvFbScale;
        for(0 => int i; i < 4; i++) rvFbBase[i] * rvFbScale => rvFb[i].gain;
        dlyWetL.gain() + (dlyWetTarget - dlyWetL.gain()) * fxCoef => float dw;
        dw => dlyWetL.gain; dw => dlyWetR.gain;
        dlyFbL.gain() + (dlyFbTarget - dlyFbL.gain()) * fxCoef => float df;
        df => dlyFbL.gain; df => dlyFbR.gain;

        masterGain + (masterTarget - masterGain) * 0.0004 => masterGain;
        masterGain * volume * MIX_TRIM => masterL.gain;
        masterGain * volume * MIX_TRIM => masterR.gain;

        1::ms => now;
    }
}

// Melodica vibrato arrives after the note has spoken.
fun void vibrato() {
    while(true) {
        ldT + 4.0 => ldT;
        0.0 => float depth;
        if(ldT > 160.0) {
            (ldT - 160.0) / 300.0 => depth;
            if(depth > 1.0) 1.0 => depth;
            depth * 0.007 => depth;
        }
        1.0 + depth * Math.sin(6.2832 * 5.4 * ldT / 1000.0) => float vib;
        ldBase * vib => ldP1.freq;
        ldBase * 1.003 * vib => ldP2.freq;
        ldBase * 0.997 * vib => ldS.freq;
        ldBase * vib => ldSn.freq;
        4::ms => now;
    }
}

fun void kickShred(float vel) {
    kickGen + 1 => kickGen;
    kickGen => int mine;
    0.0 => kickOsc.phase;
    kickClickEnv.keyOn();
    for(0 => int t; t < 260; t++) {
        if(mine != kickGen) return;
        50.0 + 150.0 * Math.exp(-t / 10.0) => kickOsc.freq;
        vel * Math.exp(-t / 55.0) => kickEnvG.gain;
        1::ms => now;
    }
    0.0 => kickEnvG.gain;
}

spork ~ glide();
spork ~ vibrato();

// ============ DRUM VOICES (synth and sample paths share one velocity scale) ============
fun void kickHit(float vel) {
    1.0 => float layer;
    if(useSamples) {
        0.3 => layer;
        0 => smpKick.pos;
        smpKickEnv.keyOn();
        vel * SMP_KICK => smpKickG.gain;
    }
    spork ~ kickShred(vel * 0.9 * layer);
    vel * 0.2 * layer => kickClick.gain;
}

fun void hatHit(float vel) {
    0.15 + 0.85 * vel => float a;
    if(useSamples) { 0 => smpHat.pos; a * SMP_HAT => smpHatG.gain; a * SYN_HAT * 0.3 => chG.gain; }
    else a * SYN_HAT => chG.gain;
    chEnv.keyOn();
}

fun void ohatHit(float vel) {
    0.15 + 0.85 * vel => float a;
    if(useSamples) { 0 => smpHatOpen.pos; smpHatOpenEnv.keyOn(); a * SMP_OHAT => smpHatOpenG.gain; a * SYN_OHAT * 0.3 => ohG.gain; }
    else a * SYN_OHAT => ohG.gain;
    ohEnv.keyOn();
}

fun void shakerHit(float vel) {
    if(useSamples) { 0 => smpShaker.pos; smpShEnv.keyOn(); (0.15 + 0.85 * vel) * SMP_SHAKER => smpShakerG.gain; }
    else hatHit(vel * 0.5);
}

fun void tambHit(float vel) {
    if(useSamples) { 0 => smpTamb.pos; smpTbEnv.keyOn(); (0.2 + 0.8 * vel) * SMP_TAMB => smpTambG.gain; }
    else hatHit(vel * 0.7);
}

fun void cowHit(float vel) {
    if(useSamples) { 0 => smpCow.pos; smpCbEnv.keyOn(); (0.2 + 0.8 * vel) * SMP_COW => smpCowG.gain; }
}

fun void rimHit(float vel, float send) {
    if(useSamples) { 0 => smpRimshot.pos; vel * SMP_RIM => smpRimshotG.gain; vel * SYN_RIM * 0.3 => snrG.gain; }
    else vel * SYN_RIM => snrG.gain;
    snrEnv.keyOn();
    send => snrToDelay.gain;
}

fun void snareHit(float vel) {
    if(useSamples) { 0 => smpSnare.pos; smpSnareEnv.keyOn(); vel * SMP_SNARE => smpSnareG.gain; vel * SYN_SNARE * 0.3 => snareG.gain; }
    else vel * SYN_SNARE => snareG.gain;
    snareEnv.keyOn();
}

// Triplet-feel rim roll into the next bar or pass.
fun void tripletRoll(int n, float v0, float v1, dur gap, float send) {
    for(0 => int i; i < n; i++) {
        v0 + (v1 - v0) * i / (n - 1) $ float => float v;
        rimHit(v, send);
        gap => now;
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
            newScale % scales.cap() => scaleType;
            if(scaleType < 0) 0 => scaleType;
            newSeed % 256 => seed;
            for(0 => int qi; qi < 4; qi++)
                for(0 => int pj; pj < 4; pj++)
                    allProgs[scaleType][qi][pj] => progs[qi][pj];
            (seed / 3) % progs.cap() => progIdx;
            -1 => phraseBar;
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
            newEnergy => pendingEnergy;
            1 => energyPending;
            0 => barsSinceEvent;

            if(masterTarget < 0.01 && newEnergy >= 2) {
                if(Math.random2(0, 1) == 0) {
                    1 => introActive;
                    0 => introBar;
                    if(Math.random2(0, 1) == 0) 2 => introLen;
                    else 4 => introLen;
                    1000.0 => hpfTarget;
                    1000.0 => hpfCur;
                    setHPF(hpfCur);
                }
            }
            // The change lands on the next 4-bar boundary, or at once from silence.
            if(masterTarget < 0.01) {
                pendingEnergy => energy;
                0 => energyPending;
            }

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
    nf.write("genre reggae\n");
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
    if(s == 1) writeNow();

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

        phraseBar + 1 => phraseBar;
        if(phraseBar >= 16) {
            0 => phraseBar;
            phraseRepeat + 1 => phraseRepeat;
            for(0 => int ci; ci < 4; ci++) -1 => chordSub[ci];
            if(phraseRepeat % 3 == 2 && energy >= 2) {
                (seed * 13 + phraseRepeat) % 4 => int subIdx;
                (progs[progIdx][subIdx] + 3) % 7 => int subRoot;
                if(isRealTriad(subRoot)) subRoot => chordSub[subIdx];
            }
            setForm();
        }
        phraseBar % 4 => chordIdx;
        progs[progIdx][chordIdx] => chordRoot;
        if(chordSub[chordIdx] >= 0) chordSub[chordIdx] => chordRoot;
        voiceChord();
        bassRootFor(chordRoot) => lastBassRoot;
        leadRootFor(chordRoot) => lastLeadRoot;

        if(phraseBar % 4 == 0) {
            if(energyPending) {
                pendingEnergy => energy;
                0 => energyPending;
                if(energy < 2) 0.0 => ldAmpTarget;
            }
            if(barsSinceEvent > 6 && energy > 0) {
                energy - 1 => energy;
                0 => barsSinceEvent;
                if(energy < 2) 0.0 => ldAmpTarget;
            }
        }

        if(barsSinceEvent > 10 && energy == 0) 0.0 => masterTarget;

        0 => drumFill;
        if(energy >= 1 && motifGenerated) {
            if(phraseBar == 15) 2 => drumFill;
            else if(phraseBar % 4 == 3) 1 => drumFill;
        }
        0 => stopBar;
        if(phraseBar == 15 && passStop && energy >= 2 && motifGenerated) 1 => stopBar;

        if(dropBars > 0) {
            dropBars - 1 => dropBars;
            if(dropBars == 0) 0.0004 => fxCoef;
        }
        if(introActive) {
            introBar + 1 => introBar;
            if(introBar > introLen) {
                0 => introActive;
                1 => dropBars;
                0.005 => fxCoef;
            }
        }

        if(fxType == 0 && energy >= 2 && motifGenerated && phraseBar == 12 && !introActive) {
            (seed * 7 + stepCount / 320) % 5 => int fxRoll;
            if(fxRoll <= 1) {
                1 + (seed / 5 + stepCount / 320) % 3 => fxType;
                0 => fxBar;
                4 => fxLen;
            }
        }
        if(fxType > 0) {
            fxBar + 1 => fxBar;
            if(fxBar > fxLen) { 0 => fxType; 0 => fxBar; }
        }
    }

    // ---- FX / INTRO TARGETS (continuous across the bar; the smoothers glide to them) ----
    20.0 => float tHPF;
    1.0 => float rvMixMul; 1.0 => float rvFbMul; 1.0 => float dlyWetMul; 1.0 => float dlyFbMul;
    if(introActive) {
        ((introBar - 1) * 16 + s) $ float / (introLen * 16) $ float => float p;
        1000.0 * (1.0 - p) * (1.0 - p) + 20.0 => tHPF;
        1.4 => rvMixMul; 1.1 => rvFbMul; 1.7 => dlyWetMul; 1.12 => dlyFbMul;
    } else if(fxType > 0) {
        ((fxBar - 1) * 16 + s) $ float / (fxLen * 16) $ float => float p;
        if(fxType == 1) 20.0 + p * p * 450.0 => tHPF;
        else if(fxType == 2) { 1.0 + p * 0.65 => rvMixMul; 1.0 + p * 0.25 => rvFbMul; }
        else { 1.0 + p * 1.3 => dlyWetMul; 1.0 + p * 0.27 => dlyFbMul; }
    }
    tHPF => hpfTarget;
    RV_MIX * rvMixMul => rvMixTarget;
    rvFbMul => rvFbScaleTarget;
    DLY_WET * dlyWetMul => dlyWetTarget;
    DLY_FB * dlyFbMul => dlyFbTarget;

    // ---- ARRANGEMENT ----
    0 => int arrLevel;
    3 => int dl;
    if(motifGenerated) { arrangement[phraseBar] => arrLevel; drumArr[phraseBar] => dl; }
    if(energy < 2) { if(arrLevel > 1) 1 => arrLevel; }
    if(energy == 0 && dl > 2) 2 => dl;
    arrLevel => arrLevelG;
    // After beat 3 of a unison-stop bar only the pickup roll sounds.
    0 => int quiet;
    if(stopBar && s >= 9) 1 => quiet;
    if(stopBar && s == 9) {
        bassEnv.keyOff(); ldEnv.keyOff(); hnEnv.keyOff();
        0 => bassHold; 0 => ldHold; 0 => hnHold;
        0.0 => ldAmpTarget;
    }

    // ---- KICK ----
    if(!quiet && dl >= 2 && kPat[energy][s]) {
        0.5 + 0.5 * (kickVel[s] + jitter(seed * 7919 + stepCount * 31 + 1)) => float kVel;
        if(energy == 0) kVel * 0.6 => kVel;
        kickHit(kVel);
    }

    // ---- HATS, SHAKER, TAMBOURINE, COWBELL ----
    if(!quiet && dl >= 1) {
        if(chPat[energy][s]) {
            hatVel[s] + jitter(seed * 7919 + stepCount * 31 + 2) => float hv;
            if(energy == 0) hv * 0.6 => hv;
            hatHit(hv);
        }
        if(ohPat[energy][s]) ohatHit(hatVel[s] + jitter(seed * 7919 + stepCount * 31 + 3));
        if(shPat[energy][s]) shakerHit(shVel[s] + jitter(seed * 7919 + stepCount * 31 + 6));
    }
    if(!quiet && dl >= 3) {
        if(tbPat[energy][s]) tambHit(0.7 + jitter(seed * 7919 + stepCount * 31 + 7));
        if(cbPat[energy][s] && phraseBar % 2 == 1) cowHit(0.6 + jitter(seed * 7919 + stepCount * 31 + 8));
    }

    // ---- RIMSHOT AND SNARE (one-drop on beat 3; ghosts on 2 and 4 in rockers) ----
    if(!quiet && dl >= 2 && snrPat[energy][s]) {
        0.0 => float send;
        if((seed + stepCount) % 3 == 0) 1.0 => send;
        if(passType == 3 && phraseBar % 2 == 0) 1.0 => send;
        rimHit(snrVel[s] + jitter(seed * 7919 + stepCount * 31 + 4), send);
        if(s == 8 && energy >= 2 && dl >= 3) snareHit(0.6);
    }

    // ---- DRUM MICRO-VARIATION ----
    if(!quiet && energy >= 2 && dl >= 3) {
        (seed + phraseBar * 7) % 8 => int drumVar;
        if(drumVar < 3 && s == 9 && !chPat[energy][s]) hatHit(0.25);
        if(drumVar >= 6 && s == 5 && !ohPat[energy][s]) ohatHit(0.25);
    }

    // ---- DRUM FILLS AND PICKUPS ----
    if(drumFill > 0 && energy >= 1 && dl >= 1) {
        if(drumFill == 2) {
            if(stopBar) {
                if(s == 12) spork ~ tripletRoll(3, 0.45, 0.9, stepDur * 1.3333, 1.0);
            } else if(s == 10) {
                spork ~ tripletRoll(5, 0.35, 0.95, stepDur * 1.2, 1.0);
            }
            if(s == 14 && !stopBar && !ohPat[energy][s]) ohatHit(0.7);
        } else if(energy >= 2 && s == 12) {
            spork ~ tripletRoll(3, 0.3, 0.55, stepDur * 1.3333, 1.0);
        }
    }

    // ---- CHORD TONES / SKANK GUITAR (beats 2 and 4, upstrokes between) ----
    if(skankGate) { skankChop.keyOff(); 0 => skankGate; }
    skankPat[energy][s] => int skAct;
    if(stopBar && s == 8) 1 => skAct;
    if(!quiet && energy >= 2 && arrLevel >= 2 && dl >= 2 && skAct > 0) {
        scales[scaleType] @=> int curScl[];
        1.0 + jitter(seed * 7919 + stepCount * 31 + 5) => float skJit;
        (curScl[(chordRoot + 2) % 7] - curScl[chordRoot % 7] + 12) % 12 => int third;
        (note(chordRoot, 0) % 12 + 12) % 12 => int rootPc;
        -1 => int pick; 99 => int bestShift;
        -1 => int pick2; 99 => int shift2;
        if(useSkankSamples) {
            for(0 => int i; i < 4; i++) {
                if(skMinor[i] == (third == 3)) {
                    ((rootPc - skRoot[i] + 18) % 12) - 6 => int sh;
                    if(iabs(sh) < iabs(bestShift)) {
                        pick => pick2; bestShift => shift2;
                        i => pick; sh => bestShift;
                    } else if(iabs(sh) < iabs(shift2)) { i => pick2; sh => shift2; }
                }
            }
            // upstrokes take a different sample of the same quality when one is in reach
            if(skAct == 2 && pick2 >= 0 && iabs(shift2) <= 5) { pick2 => pick; shift2 => bestShift; }
        }
        if(pick >= 0 && iabs(bestShift) <= 5) {
            for(0 => int i; i < 4; i++) smpSkank[i].samples() => smpSkank[i].pos;
            Math.pow(2.0, bestShift / 12.0) => smpSkank[pick].rate;
            0 => smpSkank[pick].pos;
            (0.42 + Math.random2f(0.0, 0.08)) * skJit * skTrim[pick] => float sg;
            if(skAct == 2) {
                smpSkankEnv.set(1::ms, 70::ms, 0.0, 8::ms);
                sg * 0.55 => sg;
            } else smpSkankEnv.set(1::ms, 170::ms, 0.0, 10::ms);
            sg => smpSkankG.gain;
            smpSkankEnv.keyOn();
        } else {
            for(0 => int v; v < 3; v++) {
                Std.mtof(vo[v]) => float f;
                f * 0.998 => skV[v * 2].freq;
                f * 1.002 => skV[v * 2 + 1].freq;
                0.11 => skV[v * 2].gain;
                0.11 => skV[v * 2 + 1].gain;
            }
            if(skAct == 2) { 0.0 => skV[0].gain; 0.0 => skV[1].gain; }
            1400.0 + (phraseBar % 4) * 150.0 => float bp;
            if(s == 12) bp + 300.0 => bp;
            if(skAct == 2) bp + 500.0 => bp;
            bp => skankBP.freq;
            1.1 => float skVel;
            if(energy >= 3) 1.2 => skVel;
            if(skAct == 2) skVel * 0.55 => skVel;
            skVel * skJit => skankG.gain;
            if(skAct == 2) skankChop.set(1::ms, 40::ms, 0.0, 8::ms);
            else skankChop.set(1::ms, 70::ms, 0.0, 12::ms);
            skankChop.keyOn();
            1 => skankGate;
        }
    }

    // ---- BASS ----
    if(bassHold > 0) { bassHold - 1 => bassHold; if(bassHold == 0) bassEnv.keyOff(); }
    if(!quiet && energy >= 1 && arrLevel >= 1 && motifGenerated) {
        phraseStep % PHRASE_LEN => int bStep;
        bassLine[bStep] => int bDeg;
        bStep % 16 => int bLocal;
        if(energy == 1 && bLocal != 0 && bLocal != 6 && bLocal != 8) REST => bDeg;
        -1 => int bassMidi;
        0 => int pickup;
        if(bLocal == 14 && energy >= 2) {
            (chordIdx + 1) % 4 => int nIdx;
            progs[progIdx][nIdx] => int nRoot;
            if(phraseBar < 15 && chordSub[nIdx] >= 0) chordSub[nIdx] => nRoot;
            if(phraseBar == 15) progs[progIdx][0] => nRoot;
            bassRootFor(nRoot) => int target;
            note(nRoot - 1, 2) => int below;
            while(below >= target) below - 12 => below;
            while(below < target - 6) below + 12 => below;
            note(nRoot + 1, 2) => int above;
            while(above <= target) above + 12 => above;
            while(above > target + 6) above - 12 => above;
            if(iabs(above - lastBassMidi) < iabs(below - lastBassMidi)) above => bassMidi;
            else below => bassMidi;
            0 => bDeg;
            1 => pickup;
        }
        if(energy >= 3 && phraseBar % 8 == 7 && (seed + phraseBar + phraseRepeat) % 3 == 0) {
            [0, -1, 2, -1, 4, -1, 5, -1, 4, -1, 2, -1, 0, -1, 0, -1] @=> int run[];
            -1 => bassMidi;
            run[bLocal] => bDeg;
            if(bDeg < 0) REST => bDeg;
        }
        if(bDeg > REST) {
            if(bassMidi < 0) lastBassRoot + ival(bDeg) => bassMidi;
            while(bassMidi < 28) bassMidi + 12 => bassMidi;
            while(bassMidi > 48) bassMidi - 12 => bassMidi;
            bassMidi => lastBassMidi;
            Std.mtof(bassMidi) => float bFreq;
            bFreq => bassOsc1.freq;
            bFreq * 1.002 => bassOsc2.freq;
            bassDriftPhase + 0.0001 => bassDriftPhase;
            bassOsc2.freq() + Math.sin(bassDriftPhase) * 0.3 => bassOsc2.freq;
            bFreq => bassSub.freq;
            if(s % 4 != 0) 520.0 => bassFiltTarget;
            else 300.0 => bassFiltTarget;
            if(pickup || !isCT(bDeg)) 1 => bassHold;
            else if(s % 8 == 0) 4 => bassHold;
            else 2 => bassHold;
            if(s == 0) 0.34 => bassG.gain; else 0.29 => bassG.gain;
            bassEnv.keyOn();
        }
    }

    // ---- ORGAN BUBBLE ----
    if(s == 0 && arrLevel >= 2) {
        Std.mtof(vo[0] - 12) => float f0;
        Std.mtof(vo[1] - 12) => float f1;
        Std.mtof(vo[2] - 12) => float f2;
        f0 * 0.998 => orgA1.freq;
        f1 => orgA2.freq;
        f0 * 2.0 => orgAOct.freq;
        f0 * 3.0 => orgA5.freq;
        f2 * 1.002 => orgB1.freq;
        f1 * 1.003 => orgB2.freq;
        f1 * 2.0 => orgB4.freq;
        phraseBar % 4 => int barInChord;
        if(barInChord < 2) 0.18 => padGainTarget;
        else if(barInChord == 2) 0.26 => padGainTarget;
        else 0.12 => padGainTarget;
        if(energy >= 3) padGainTarget * 1.3 => padGainTarget;
        800.0 + barInChord * 180.0 => padFiltTarget;
    } else if(arrLevel < 2) {
        0.0 => padGainTarget;
    }
    if(orgGate) { orgEnvL.keyOff(); orgEnvR.keyOff(); 0 => orgGate; }
    bubPat[energy][s] => int orgOn;
    if(stopBar && s == 8) 1 => orgOn;
    if(!quiet && arrLevel >= 2 && orgOn) {
        if(s % 2 == 1) { 0.55 => orgHitL.gain; 0.55 => orgHitR.gain; }
        else { 1.0 => orgHitL.gain; 1.0 => orgHitR.gain; }
        orgEnvL.keyOn(); orgEnvR.keyOn();
        orgClickEnv.keyOn();
        1 => orgGate;
    }

    // ---- LEAD ----
    if(ldHold > 0) { ldHold - 1 => ldHold; if(ldHold == 0) { ldEnv.keyOff(); ldBrEnv.keyOff(); } }
    if(hnHold > 0) { hnHold - 1 => hnHold; if(hnHold == 0) hnEnv.keyOff(); }
    if(!quiet && motifGenerated && arrLevel >= 3) {
        phraseStep % PHRASE_LEN => int ps;
        motif[ps] => int deg;
        phraseBar / 4 => int motifRep;
        0 => int approach;
        0 => int jump;
        // In the answered pass the horn takes bar 3 of each cycle
        if(passType == 2 && ps >= 32 && ps < 48) REST => deg;
        if(motifRep == 1 && deg > REST && noteCount > 0 &&
           ps == noteSteps[(seed + phraseRepeat * 5) % noteCount]) REST => deg;
        if(motifRep == 2 && deg > REST && ps == peakStep) 1 => jump;
        if(motifRep == 3 && deg == REST && !(passType == 2 && ps >= 31 && ps < 48)) {
            (ps + 1) % PHRASE_LEN => int nx;
            if(motif[nx] > REST && nx % 16 != 0 && (seed + nx + phraseRepeat * 5) % 3 == 0) {
                motif[nx] - 1 => deg;
                1 => approach;
            }
        }
        if(deg > REST) {
            lastLeadRoot + ival(deg) => int ldMidi;
            if(jump && ldMidi + 12 <= 88) ldMidi + 12 => ldMidi;
            ldMidi => lastLeadMidi;
            Std.mtof(ldMidi) => ldBase;
            0.0 => ldT;

            ps % 16 => int localStep;
            0.13 => float ldVel;
            if(localStep % 4 == 0) 0.17 => ldVel;
            else if(localStep % 2 == 0) 0.15 => ldVel;
            if(ps >= 32 && ps < 48) ldVel * 1.15 => ldVel;
            if(ps >= 48) ldVel * 0.75 => ldVel;
            if(approach) ldVel * 0.8 => ldVel;
            1000.0 + Math.random2f(0.0, 400.0) => ldFiltTarget;
            ldVel * 2.4 => ldAmpTarget;
            ldEnv.keyOn();
            ldBrEnv.keyOn();
            if(isCT(deg)) 3 => ldHold; else 1 => ldHold;

            if(delayThrow[ps] && !approach) 1.0 => ldToDelay.gain;
            else 0.0 => ldToDelay.gain;
        }
    } else if(arrLevel < 3 && !quiet) {
        0.0 => ldAmpTarget;
        0.0 => ldToDelay.gain;
    }

    // ---- HORN ANSWER (answered pass, bar 3 of each cycle) ----
    if(!quiet && motifGenerated && passType == 2 && arrLevel >= 3) {
        phraseStep % PHRASE_LEN => int hs;
        hornLine[hs] => int hd;
        if(hd > REST) {
            lastLeadRoot - 12 + ival(hd) => int hm;
            Std.mtof(hm) => float hf;
            hf => hnA.freq;
            hf * 1.004 => hnB.freq;
            if(hs % 4 == 0) 0.55 => hnG.gain; else 0.45 => hnG.gain;
            hnEnv.keyOn();
            2 => hnHold;
        }
    }

    if(motifGenerated) {
        phraseStep + 1 => phraseStep;
        if(phraseStep >= PHRASE_LEN) 0 => phraseStep;
    }

    stepDur => dur thisStepDur;
    if(s % 2 == 0) stepDur * 2.0 * swingAmt => thisStepDur;
    else stepDur * 2.0 * (1.0 - swingAmt) => thisStepDur;
    thisStepDur => now;

    stepCount + 1 => stepCount;
}
