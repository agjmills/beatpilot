// Beatpilot techno engine.
// Reads <run dir>/state (see lib/paths.sh), written by the adapters or the mod.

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

me.dir() + "/../samples/techno/" => string smpDir;
0 => int useSamples;

128.0 => float BPM;
(60.0 / BPM / 4.0)::second => dur stepDur;
0.62 => float swingAmt;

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

0 => int fxType;  // 0=none, 1=hpf_sweep, 2=reverb_wash, 3=delay_swell
0 => int fxBar;
0 => int fxLen;

0 => int introActive;
0 => int introBar;
0 => int introLen;

// Roots are degrees of the 7-note scale; every one is a real triad in all four scales.
[[0, 3, 6, 2], [0, 6, 2, 3], [0, 2, 3, 6], [0, 6, 3, 2]] @=> int progs[][];
0 => int progIdx;
0 => int chordIdx;
0 => int chordRoot;
0 => int phraseBar;
0 => int phraseRepeat;
int chordSub[4];

64 => int PHRASE_LEN;
int motif[64];
int bassLine[64];
-99 => int REST;
0 => int motifGenerated;
0 => int phraseStep;
0 => int dropAt;
0 => int peakAt;

int arrangement[16];

0 => int transition;      // 0=none, 2=build (kick out, riser), 3=impact
0 => int transitionBars;
0 => int transitionStep;

[[0,2,3,5,7,8,10], [0,1,3,5,7,8,10], [0,2,3,5,7,9,10], [0,1,3,5,7,9,10]] @=> int scales[][];

fun int floorDiv(int a, int b) {
    a / b => int q;
    if((a % b != 0) && ((a < 0) != (b < 0))) q - 1 => q;
    return q;
}

fun int floorMod(int a, int b) {
    return a - floorDiv(a, b) * b;
}

fun float jitter(int n) {
    (n * 1103515245 + 12345) & 0x7fffffff => int h;
    return ((h >> 8) % 1001 - 500) / 10000.0;
}

fun int note(int degree, int octave) {
    scales[scaleType] @=> int scl[];
    scl.cap() => int n;
    floorDiv(degree, n) => int oct;
    degree - oct * n => int idx;
    0 => int kOff;
    if(key >= 7) -12 => kOff;
    return key + kOff + octave * 12 + scl[idx] + oct * 12;
}

fun int chordShift(int r) {
    if(r >= 4) return r - 7;
    return r;
}

fun int chordOk(int r) {
    note(r + 2, 4) - note(r, 4) => int a;
    note(r + 4, 4) - note(r + 2, 4) => int b;
    return (a == 3 && b == 4) || (a == 4 && b == 3);
}

fun int snapChord(int deg, int root) {
    for(0 => int d; d <= 2; d++) {
        floorMod(deg - d - root, 7) => int m1;
        if(m1 == 0 || m1 == 2 || m1 == 4) return deg - d;
        floorMod(deg + d - root, 7) => int m2;
        if(m2 == 0 || m2 == 2 || m2 == 4) return deg + d;
    }
    return deg;
}

fun int progFromSeed(int sd) {
    return (sd / 5) % progs.cap();
}

0 => int formPass;
0 => int activeProg;
-1 => int pendingEnergy;
int drumLvl[16];

// Drum levels: 0 out, 1 tops only, 2 kick and hats, 3 full groove.
fun void setForm() {
    phraseRepeat % 6 => formPass;
    [[1,1,1,1, 2,2,2,2, 3,3,3,3, 2,2,2,2],
     [1,1,1,1, 3,3,3,3, 2,2,2,2, 3,3,3,3],
     [3,3,3,3, 3,3,3,3, 2,2,2,2, 1,1,2,2]] @=> int tmpl[][];
    [[2,3,3,3], [3,3,3,3], [3,3,3,3], [1,1,1,1], [3,3,3,3], [3,3,3,2]] @=> int dl[][];
    seed / 17 => int off;
    for(0 => int i; i < 16; i++) {
        if(formPass < 3) tmpl[(off + formPass) % 3][i] => arrangement[i];
        else if(formPass == 3) {
            [2,2,2,2, 3,3,3,3, 2,2,2,2, 2,2,2,2] @=> int bd[];
            bd[i] => arrangement[i];
        } else if(formPass == 4) 3 => arrangement[i];
        else {
            [1,1,1,1, 2,2,2,2, 1,1,1,1, 2,2,2,2] @=> int vs[];
            vs[i] => arrangement[i];
        }
        dl[formPass][i / 4] => drumLvl[i];
    }
    progIdx => activeProg;
    if(formPass == 4) (progIdx + 1) % progs.cap() => activeProg;
}

fun void generateMotif() {
    seed => int s;
    for(0 => int i; i < PHRASE_LEN; i++) REST => motif[i];

    int cellDeg[3];
    int cellPos[3];

    0 => cellDeg[0];
    [1, 2, -1, 2, 1, -2] @=> int leaps[];
    leaps[s % leaps.cap()] => int leap1;
    leap1 => cellDeg[1];
    [-1, 0, 1, -1, 0] @=> int resolves[];
    resolves[(s / 7) % resolves.cap()] => int resolve;
    cellDeg[1] + resolve => cellDeg[2];
    if(cellDeg[2] == cellDeg[0]) {
        // a neighbour wobble is its own retrograde
        if(leap1 > 0) 1 => resolve; else -1 => resolve;
        cellDeg[1] + resolve => cellDeg[2];
    }

    [[0, 2, 4], [0, 4, 6], [0, 2, 6], [2, 4, 6], [0, 4, 8]] @=> int cellRhythms[][];
    cellRhythms[(s / 11) % cellRhythms.cap()] @=> int cR[];
    cR[0] => cellPos[0]; cR[1] => cellPos[1]; cR[2] => cellPos[2];

    (s / 13) % 3 => int varType;

    for(0 => int i; i < 3; i++) cellDeg[i] => motif[cellPos[i]];

    if(varType == 0) {
        for(0 => int i; i < 3; i++) cellDeg[i] + 2 => motif[16 + cellPos[i]];
    } else if(varType == 1) {
        cellDeg[0] => motif[16 + cellPos[0]];
        cellDeg[0] - leap1 => motif[16 + cellPos[1]];
        cellDeg[0] - leap1 - resolve => motif[16 + cellPos[2]];
    } else {
        for(0 => int i; i < 3; i++) cellDeg[2 - i] + 1 => motif[16 + cellPos[i]];
    }

    for(0 => int i; i < 3; i++) cellDeg[i] + 3 => motif[32 + cellPos[i]];
    cellDeg[0] - 1 => motif[32 + 9];
    for(0 => int i; i < 3; i++) cellDeg[i] => motif[32 + 10 + i * 2];

    cellDeg[0] + 1 => motif[48];
    cellDeg[1] => motif[52];
    0 => motif[60];

    // Offbeat 8ths keep clear of the kick.
    for(0 => int i; i < PHRASE_LEN; i++) REST => bassLine[i];
    0 => bassLine[2]; 0 => bassLine[6]; cellDeg[1] => bassLine[10]; 0 => bassLine[14];

    0 => bassLine[18]; 0 => bassLine[22]; 0 => bassLine[30];
    if(varType == 0) {
        cellDeg[1] + 2 => bassLine[26]; cellDeg[2] + 2 => bassLine[29];
    } else if(varType == 1) {
        0 - leap1 => bassLine[26]; cellDeg[0] - leap1 - resolve => bassLine[29];
    } else {
        cellDeg[2] + 1 => bassLine[26]; cellDeg[1] + 1 => bassLine[29];
    }

    0 => bassLine[34]; 0 => bassLine[35]; cellDeg[1] => bassLine[38];
    0 => bassLine[42]; cellDeg[2] => bassLine[43]; cellDeg[1] => bassLine[46];

    0 => bassLine[50]; 0 => bassLine[54]; 0 => bassLine[58]; 0 => bassLine[62];

    setForm();

    0 => phraseStep;
    1 => motifGenerated;
}

fun int leadGap(int ps) {
    for(1 => int g; g < 8; g++) {
        if(motif[(ps + g) % PHRASE_LEN] != REST) return g;
    }
    return 8;
}

// One dropped note in rep 1 and the peak note for rep 2, picked per pass.
fun void planVariation() {
    0 => int count;
    for(16 => int i; i < 56; i++) if(motif[i] != REST) count++;
    REST => dropAt;
    if(count > 0) {
        (seed + phraseRepeat * 3) % count => int k;
        0 => int seen;
        for(16 => int i; i < 56; i++) {
            if(motif[i] != REST) {
                if(seen == k) { i => dropAt; break; }
                seen++;
            }
        }
    }
    32 => peakAt;
    for(32 => int i; i < 48; i++) {
        if(motif[i] != REST && motif[i] > motif[peakAt]) i => peakAt;
    }
}

Gain masterL => HPF hpfL => Dyno limL => dac.left;
Gain masterR => HPF hpfR => Dyno limR => dac.right;
limL.limit(); 0.7 => limL.thresh; 5::ms => limL.attackTime; 100::ms => limL.releaseTime;
limR.limit(); 0.7 => limR.thresh; 5::ms => limR.attackTime; 100::ms => limR.releaseTime;
0.8 => hpfL.Q; 0.8 => hpfR.Q;
Gain duckL => masterL;
Gain duckR => masterR;
0.0 => masterL.gain; 0.0 => masterR.gain;
20.0 => float hpfCur;
20.0 => float hpfTarget;
fun void setHPF(float f) { f => hpfCur; f => hpfL.freq; f => hpfR.freq; }
setHPF(20.0);

Gain revIn => HPF revHP => blackhole;
220.0 => revHP.freq;
Gain revOutL => duckL;
Gain revOutR => duckR;
0.12 => float revMixBase;
0.36 => float revFbBase;
[43, 61, 79, 97] @=> int revMs[];
Delay rvD[4]; LPF rvLP[4]; Gain rvFb[4];
for(0 => int i; i < 4; i++) {
    revHP => rvD[i] => rvLP[i];
    if(i % 2 == 0) rvLP[i] => revOutL; else rvLP[i] => revOutR;
    (revMs[i] * 1.0)::ms => rvD[i].max => rvD[i].delay;
    2600.0 => rvLP[i].freq;
    rvLP[i] => rvFb[i];
    revFbBase => rvFb[i].gain;
}
for(0 => int i; i < 4; i++) rvFb[i] => rvD[(i + 1) % 4];
fun void setRevMix(float g) { g => revOutL.gain; g => revOutR.gain; }
fun float getRevMix() { return revOutL.gain(); }
fun void setRevFb(float g) { for(0 => int i; i < 4; i++) g => rvFb[i].gain; }
setRevMix(revMixBase);

SndBuf smpKick => Gain smpKickG;
SndBuf smpClap => ADSR smpClapEnv => Gain smpClapG;
SndBuf smpHat => ADSR smpHatEnv => Gain smpHatG;
SndBuf smpHatOpen => ADSR smpOhEnv => Gain smpOhG;
SndBuf smpRide => ADSR smpRideEnv => Gain smpRideG;
0.0 => smpRideG.gain;
smpRideEnv.set(1::ms, 450::ms, 0.0, 120::ms);
0.0 => smpKickG.gain; 0.0 => smpClapG.gain; 0.0 => smpHatG.gain; 0.0 => smpOhG.gain;
smpClapEnv.set(0.5::ms, 180::ms, 0.0, 40::ms);
smpHatEnv.set(0.3::ms, 70::ms, 0.0, 20::ms);
smpOhEnv.set(1::ms, 200::ms, 0.0, 80::ms);

// Sample gains per synth-gain unit, set so each drum matches the synth-only level.
1.6 => float SMP_KICK;
1.5 => float SMP_CLAP;
40.0 => float SMP_HAT;
37.0 => float SMP_OH;
0.85 => float SYN_KICK_SMP;
15.0 => float SMP_RIDE;

FileIO smpTest;
if(smpTest.open(smpDir + "kick.wav", FileIO.READ)) {
    smpTest.close();
    smpKick.read(smpDir + "kick.wav");
    smpClap.read(smpDir + "clap.wav");
    smpHat.read(smpDir + "hat_closed.wav");
    smpHatOpen.read(smpDir + "hat_open.wav");
    smpRide.read(smpDir + "ride.wav");
    smpRide.samples() => smpRide.pos;
    smpKick.samples() => smpKick.pos;
    smpClap.samples() => smpClap.pos;
    smpHat.samples() => smpHat.pos;
    smpHatOpen.samples() => smpHatOpen.pos;
    1 => useSamples;
    <<< "Beatpilot [techno]: samples loaded" >>>;
} else {
    <<< "Beatpilot [techno]: no samples found, using synthesis" >>>;
}

SinOsc kickOsc => Gain kickEnvG => Gain kickBus => Pan2 kickP;
smpKickG => kickBus;
kickP.left => masterL; kickP.right => masterR;
0.0 => kickEnvG.gain;
0.5 => kickBus.gain;
Noise kickClick => BPF kickClickBP => ADSR kickClickEnv => kickBus;
3500.0 => kickClickBP.freq; 1.5 => kickClickBP.Q;
kickClickEnv.set(0.2::ms, 8::ms, 0.0, 3::ms);
0.3 => kickClick.gain;
0 => int kickGen;

[[1,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0],
 [1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0],
 [1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0],
 [1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0]] @=> int kPat[][];

[1.0, 0.3, 0.7, 0.3, 1.0, 0.3, 0.7, 0.4, 1.0, 0.3, 0.7, 0.3, 1.0, 0.35, 0.7, 0.5] @=> float hatVel[];
[1.0, 0.0, 0.0, 0.0, 0.9, 0.0, 0.0, 0.0, 0.95, 0.0, 0.0, 0.0, 0.85, 0.0, 0.8, 0.0] @=> float kickVel[];

fun void kickHit(float vel) {
    kickGen + 1 => kickGen;
    kickGen => int myGen;
    0.0 => kickOsc.phase;
    0 => smpKick.pos;
    1.0 => float synMul;
    if(useSamples) SYN_KICK_SMP => synMul;
    0.35 => float dd;
    if(energy >= 2) 0.55 => dd;
    0.0 => float t;
    while(t < 260.0 && kickGen == myGen) {
        50.0 + 170.0 * Math.exp(-t / 11.0) => kickOsc.freq;
        vel * 0.8 * synMul * Math.exp(-t / 52.0) => kickEnvG.gain;
        (t + 1.0) / 4.0 => float att;
        if(att > 1.0) 1.0 => att;
        1.0 - dd * vel * att * Math.exp(-t / 90.0) => float dk;
        dk => duckL.gain; dk => duckR.gain;
        if(useSamples) {
            1.0 => float f;
            if(t > 60.0) (190.0 - t) / 130.0 => f;
            if(f < 0.0) 0.0 => f;
            vel * SMP_KICK * f => smpKickG.gain;
        }
        1::ms => now;
        t + 1.0 => t;
    }
    if(kickGen == myGen) { 0.0 => kickEnvG.gain; 0.0 => smpKickG.gain; 1.0 => duckL.gain; 1.0 => duckR.gain; }
}

Noise chN => HPF chHP => ADSR chEnv => Gain chG => Pan2 hatP;
smpHatG => hatP;
hatP.left => masterL; hatP.right => masterR;
0.3 => hatP.pan;
8000.0 => chHP.freq;
chEnv.set(0.3::ms, 22::ms, 0.0, 5::ms);
0.07 => chG.gain;

[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0],
 [0,1,0,0,0,1,0,0,0,1,0,0,0,1,0,1],
 [0,1,0,1,0,1,0,0,0,1,0,1,0,1,0,1]] @=> int chPat[][];

Noise ohN => BPF ohBP => ADSR ohEnv => Gain ohG => Pan2 ohP;
smpOhG => ohP;
smpRideG => ohP;
ohP.left => masterL; ohP.right => masterR;
-0.3 => ohP.pan;
9000.0 => ohBP.freq; 1.5 => ohBP.Q;
ohEnv.set(1::ms, 150::ms, 0.03, 100::ms);
0.05 => ohG.gain;

[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0],
 [0,0,1,0,0,0,1,0,0,0,1,0,0,0,1,0]] @=> int ohPat[][];

Noise clpN => BPF clpBP => ADSR clpEnv => Gain clpG => Pan2 clapP;
smpClapG => clapP;
clapP.left => masterL; clapP.right => masterR;
1200.0 => clpBP.freq; 2.0 => clpBP.Q;
clpEnv.set(0.5::ms, 60::ms, 0.0, 20::ms);
0.0 => clpG.gain;
Gain clpSend => revIn; 0.5 => clpSend.gain;
clpG => clpSend; smpClapG => clpSend;
6.0 => float CLAPX;

[[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0],
 [0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0]] @=> int clpPat[][];

fun void hatC(float g) {
    if(useSamples) { 0 => smpHat.pos; g * SMP_HAT => smpHatG.gain; smpHatEnv.keyOn(); }
    else { g => chG.gain; chEnv.keyOn(); }
}
fun void hatO(float g) {
    if(useSamples) { 0 => smpHatOpen.pos; g * SMP_OH => smpOhG.gain; smpOhEnv.keyOn(); }
    else { g => ohG.gain; ohEnv.keyOn(); }
}
fun void ride(float g) {
    if(useSamples) { 0 => smpRide.pos; g * SMP_RIDE => smpRideG.gain; smpRideEnv.keyOn(); }
    else hatO(g);
}
fun void clapHit(float g) {
    [0.45, 0.65, 0.85, 1.0] @=> float lv[];
    [0, 9, 10, 10] @=> int gap[];
    for(0 => int i; i < 4; i++) {
        gap[i]::ms => now;
        if(useSamples) { 0 => smpClap.pos; g * lv[i] * SMP_CLAP => smpClapG.gain; smpClapEnv.keyOn(); }
        else {
            if(i == 3) clpEnv.decayTime(70::ms); else clpEnv.decayTime(12::ms);
            g * lv[i] => clpG.gain;
            clpEnv.keyOn();
        }
    }
}
fun void clap(float g) { spork ~ clapHit(g); }

TriOsc bassOsc => LPF bassF => ADSR bassEnv => Gain bassG => Pan2 bassP;
SawOsc bassOsc2 => bassF;
SawOsc bassOsc3 => bassF;
Step bStep => ADSR bassFEnv => blackhole;
1.0 => bStep.next;
bassFEnv.set(1::ms, 140::ms, 0.0, 40::ms);
400.0 => float bassFBase;
900.0 => float bassFEnvAmt;
bassP.left => masterL; bassP.right => masterR;
0.5 => bassOsc.gain; 0.4 => bassOsc2.gain; 0.5 => bassOsc3.gain;
400.0 => bassF.freq; 2.5 => bassF.Q;
bassEnv.set(2::ms, 150::ms, 0.0, 30::ms);
0.30 => bassG.gain;
200.0 => float bassFiltTarget;

SawOsc ldOsc1 => LPF ldF => ADSR ldEnv => Gain ldDry => Pan2 ldP;
SawOsc ldOsc2 => ldF;
SqrOsc ldOsc3 => ldF;
Step ldStep => ADSR ldFEnv => blackhole;
1.0 => ldStep.next;
ldFEnv.set(2::ms, 220::ms, 0.0, 100::ms);
1000.0 => float ldFBase;
1500.0 => float ldFEnvAmt;
ldP.left => duckL; ldP.right => duckR;
SinOsc ldDrift => blackhole; 0.07 => ldDrift.freq;
0.25 => ldOsc1.gain; 0.25 => ldOsc2.gain; 0.12 => ldOsc3.gain;
ldEnv.set(3::ms, 170::ms, 0.3, 120::ms);
1000.0 => ldF.freq; 2.5 => ldF.Q;
0.0 => ldDry.gain;
2.3 => float LDX;
1000.0 => float ldFiltTarget;

// Dotted-eighth delay; the wet is tapped outside the feedback loop.
ldDry => Delay ldDly1 => LPF ldDlyF => Gain ldDlyWet => Pan2 ldDlyP;
ldDlyF => Gain ldDlyFb => ldDly1;
ldDlyP.left => duckL; ldDlyP.right => duckR;
0.25 => ldDlyP.pan;
(stepDur * 3) => ldDly1.max => ldDly1.delay;
0.45 => ldDlyFb.gain;
0.30 => ldDlyWet.gain;
2500.0 => ldDlyF.freq;

TriOsc padO[6];
LPF padFL => ADSR padEnvL => Gain padGL => Pan2 padPL;
LPF padFR => ADSR padEnvR => Gain padGR => Pan2 padPR;
padPL.left => duckL; padPL.right => duckR;
padPR.left => duckL; padPR.right => duckR;
-0.4 => padPL.pan; 0.4 => padPR.pan;
for(0 => int i; i < 6; i++) {
    if(i % 2 == 0) padO[i] => padFL; else padO[i] => padFR;
}
0.17 => padO[0].gain; 0.17 => padO[1].gain;
0.17 => padO[2].gain; 0.17 => padO[3].gain;
0.17 => padO[4].gain; 0.17 => padO[5].gain;
400.0 => padFL.freq; 400.0 => padFR.freq;
1.8 => padFL.Q; 1.8 => padFR.Q;
padEnvL.set(350::ms, 50::ms, 1.0, 80::ms);
padEnvR.set(350::ms, 50::ms, 1.0, 80::ms);
0.0 => padGL.gain; 0.0 => padGR.gain;
0.0 => float padGainTarget;
400.0 => float padFiltTarget;
0.0 => float padFxOff;
REST => int padLastDeg;
0.0 => float padLfoPhase;
int padMidi[3];
-1 => padMidi[0];

fun void padSetQ(float q) { q => padFL.Q; q => padFR.Q; }
fun void padSetGain(float g) { g => padGL.gain; g => padGR.gain; }
fun float padGetGain() { return padGL.gain(); }
fun float padGetFreq() { return padFL.freq(); }
fun void padSetFreq(float f) { f => padFL.freq; f => padFR.freq; }

SawOsc stabO[4];
LPF stabF => ADSR stabEnv => Gain stabG => Pan2 stabP;
Step stabStep => ADSR stabFEnv => blackhole;
1.0 => stabStep.next;
stabFEnv.set(1::ms, 150::ms, 0.0, 50::ms);
stabEnv.set(2::ms, 110::ms, 0.0, 60::ms);
for(0 => int i; i < 4; i++) { stabO[i] => stabF; 0.12 => stabO[i].gain; }
stabP.left => duckL; stabP.right => duckR;
-0.25 => stabP.pan;
600.0 => stabF.freq; 4.0 => stabF.Q;
0.0 => stabG.gain;
600.0 => float stabFBase;
2800.0 => float stabFEnvAmt;
0.35 => float STABX;
stabG => ldDly1;
stabG => Gain stabSend => revIn; 0.3 => stabSend.gain;
[[0,0,0,1,0,0,1,0,0,0,1,0,0,1,0,0],
 [0,0,1,0,0,1,0,0,0,0,1,0,0,0,0,1],
 [0,0,0,1,0,0,0,1,0,0,0,1,0,0,1,0],
 [0,0,0,0,0,0,1,0,0,1,0,1,0,0,0,1]] @=> int stabPat[][];

fun void stabHit(int root, float v) {
    [root, root + 2, root + 4, root + 6] @=> int degs[];
    60 + floorMod(note(degs[0], 4), 12) => int m;
    for(0 => int i; i < 4; i++) {
        if(i > 0) {
            m + floorMod(note(degs[i], 4) - m, 12) => m;
        }
        Std.mtof(m) => stabO[i].freq;
    }
    v => stabG.gain;
    stabFEnv.keyOn();
    stabEnv.keyOn();
}

padGL => Gain padSend => revIn;
padGR => padSend;
0.6 => padSend.gain;
ldDry => Gain ldSend => revIn; 0.5 => ldSend.gain;
ldDlyWet => Gain dlySend => revIn; 0.4 => dlySend.gain;

Noise riserN => BPF riserBP => Gain riserG => Pan2 riserP;
riserP.left => masterL; riserP.right => masterR;
500.0 => riserBP.freq; 4.0 => riserBP.Q;
0.0 => riserG.gain;
500.0 => float riserFreqTarget;

SinOsc impactOsc => Gain impactG => Pan2 impactP;
impactP.left => masterL; impactP.right => masterR;
0.0 => impactOsc.gain;
0.0 => impactG.gain;

fun void padChange(int root) {
    padEnvL.keyOff(); padEnvR.keyOff();
    90::ms => now;
    note(root, 4) => int t0; note(root + 2, 4) => int t1; note(root + 4, 4) => int t2;
    [60 + floorMod(t0, 12), 60 + floorMod(t1, 12), 60 + floorMod(t2, 12)] @=> int tones[];
    if(padMidi[0] < 0) { t0 => padMidi[0]; t1 => padMidi[1]; t2 => padMidi[2]; }
    [[0,1,2],[0,2,1],[1,0,2],[1,2,0],[2,0,1],[2,1,0]] @=> int perms[][];
    100000 => int best;
    int pick[3];
    for(0 => int p; p < 6; p++) {
        for(-1 => int a; a <= 1; a++) for(-1 => int b; b <= 1; b++) for(-1 => int c; c <= 1; c++) {
            tones[perms[p][0]] + 12 * a => int m0;
            tones[perms[p][1]] + 12 * b => int m1;
            tones[perms[p][2]] + 12 * c => int m2;
            0 => int cost;
            Std.abs(m0 - padMidi[0]) + Std.abs(m1 - padMidi[1]) + Std.abs(m2 - padMidi[2]) => cost;
            Std.abs(m0 + m1 + m2 - 186) / 6 +=> cost;
            if(m0 < 52 || m1 < 52 || m2 < 52 || m0 > 76 || m1 > 76 || m2 > 76) 100 +=> cost;
            if(cost < best) { cost => best; m0 => pick[0]; m1 => pick[1]; m2 => pick[2]; }
        }
    }
    for(0 => int i; i < 3; i++) {
        pick[i] => padMidi[i];
        Std.mtof(pick[i]) => float f;
        f * 0.998 => padO[i * 2].freq;
        f * 1.002 => padO[i * 2 + 1].freq;
    }
    padEnvL.keyOn(); padEnvR.keyOn();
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

        newKey * 1000000 + newScale * 1000 + (newSeed % 1000) => int newSig;
        if(newTs > 0 && newSig != musicSig &&
           (musicSig < 0 || phraseBar == 15 || masterTarget < 0.01)) {
            newSig => musicSig;
            Math.srandom(newSeed * 7919 + newKey * 31 + newScale + 1);
            newKey % 12 => key;
            newScale % scales.cap() => scaleType;
            newSeed % 256 => seed;
            progFromSeed(seed) => progIdx;
            -1 => phraseBar;
            0 => chordIdx;
            0 => phraseRepeat;
            for(0 => int ci; ci < 4; ci++) -1 => chordSub[ci];
            progs[progIdx][0] => chordRoot;
            generateMotif();
        }

        if(newTs != lastEventTs && newTs > 0) {
            newTs => lastEventTs;

            newEnergy => int ne;
            if(ne > 3) 3 => ne;
            if(ne < 0) 0 => ne;
            if(masterTarget < 0.01) { ne => energy; -1 => pendingEnergy; }
            else if(ne != energy) ne => pendingEnergy;
            else -1 => pendingEnergy;
            0 => barsSinceEvent;

            if(masterTarget < 0.01 && newEnergy >= 2) {
                if(newTs % 2 == 0) {
                    1 => introActive;
                    0 => introBar;
                    if((newTs / 2) % 2 == 0) 2 => introLen;
                    else 4 => introLen;
                    2500.0 => hpfTarget;
                    setHPF(2500.0);
                }
            }

            1.0 => masterTarget;

            if(energy < 2) ldEnv.keyOff();
        }
    }
}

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
    for(0 => int i; i < progs[activeProg].cap(); i++) {
        if(i > 0) "," +=> pr;
        progs[activeProg][i] + "" +=> pr;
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
    nf.write("genre techno\n");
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

fun void smoother() {
    1.0 - Math.exp(-1.0 / 40.0) => float kHpf;
    while(true) {
        if(Std.fabs(hpfTarget - hpfCur) > 0.05) setHPF(hpfCur + (hpfTarget - hpfCur) * kHpf);

        riserBP.freq() + (riserFreqTarget - riserBP.freq()) * 0.00177 => riserBP.freq;

        bassFBase + (bassFiltTarget - bassFBase) * 0.002 => bassFBase;
        bassFBase + bassFEnv.last() * bassFEnvAmt => bassF.freq;

        ldFBase + (ldFiltTarget - ldFBase) * 0.002 => ldFBase;
        ldFBase + ldFEnv.last() * ldFEnvAmt => float lf;
        if(lf > 12000.0) 12000.0 => lf;
        lf => ldF.freq;

        0.002 => float padLfoRate;
        if(curArr >= 3) padLfoRate * 1.5 => padLfoRate;
        if(phraseBar % 4 == 2) padLfoRate * 1.3 => padLfoRate;
        if(phraseBar >= 12) padLfoRate * 0.7 => padLfoRate;
        padLfoPhase + padLfoRate / 29.0 => padLfoPhase;
        Math.sin(padLfoPhase) * 200.0 => float padLfoMod;
        padGetFreq() + ((padFiltTarget + padFxOff + padLfoMod) - padGetFreq()) * 0.000521 => float pf;
        padSetFreq(pf);
        if(padFiltTarget > 300.0) padFiltTarget * 0.99998966 => padFiltTarget;
        padSetGain(padGetGain() + (padGainTarget - padGetGain()) * 0.000347);

        if(impactG.gain() > 0.01) {
            impactG.gain() * 0.99895 => impactG.gain;
            impactOsc.freq() * 0.99993 => impactOsc.freq;
        } else {
            0.0 => impactG.gain;
            0.0 => impactOsc.gain;
        }

        stabFBase + stabFEnv.last() * stabFEnvAmt => stabF.freq;
        masterGain + (masterTarget - masterGain) * 0.000697 => masterGain;
        masterGain * volume * 1.35 => float mg;
        mg => masterL.gain; mg => masterR.gain;

        1::ms => now;
    }
}
spork ~ smoother();

while(true) {
    stepCount % 16 => int s;
    if(s == 1) writeNow();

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
            if(transitionBars <= 0) {
                if(transition == 2) {
                    3 => transition;
                    1 => transitionBars;
                } else {
                    0 => transition;
                    0 => riserG.gain;
                }
            }
        }

        phraseBar + 1 => phraseBar;
        if(phraseBar >= 16) {
            0 => phraseBar;
            phraseRepeat + 1 => phraseRepeat;
            for(0 => int ci; ci < 4; ci++) -1 => chordSub[ci];
            if(motifGenerated) setForm();
            if(phraseRepeat % 3 == 2 && energy >= 2) {
                (seed * 13 + phraseRepeat) % 4 => int subIdx;
                (progs[activeProg][subIdx] + 2) % 7 => int cand;
                if(chordOk(cand)) cand => chordSub[subIdx];
            }
        }
        if(pendingEnergy >= 0 && phraseBar % 4 == 0) {
            if(pendingEnergy > energy && transition == 0) {
                3 => transition;
                1 => transitionBars;
            }
            pendingEnergy => energy;
            -1 => pendingEnergy;
            if(energy < 2) ldEnv.keyOff();
        }
        if(formPass == 3 && phraseBar == 12 && transition == 0 && energy >= 1 && motifGenerated) {
            2 => transition;
            4 => transitionBars;
            0 => transitionStep;
        }
        phraseBar / 4 => chordIdx;
        if(chordIdx >= progs[activeProg].cap()) 0 => chordIdx;
        progs[activeProg][chordIdx] => chordRoot;
        if(chordSub[chordIdx] >= 0) chordSub[chordIdx] => chordRoot;

        if(barsSinceEvent > 6 && energy > 0 && transition == 0 && phraseBar % 4 == 0) {
            energy - 1 => energy;
            0 => barsSinceEvent;
            if(energy < 2) ldEnv.keyOff();
        }

        if(barsSinceEvent > 10 && energy == 0 && transition == 0) {
            0.0 => masterTarget;
        }

        0 => drumFill;
        if(energy >= 1 && motifGenerated) {
            if(phraseBar == 15) 2 => drumFill;
            else if(phraseBar % 4 == 3) 1 => drumFill;
        }

        if(introActive) {
            introBar + 1 => introBar;
            if(introBar > introLen) {
                0 => introActive;
                0.45 => ldDlyFb.gain;
                0.30 => ldDlyWet.gain;
                setRevMix(revMixBase);
            } else {
                0.60 => ldDlyFb.gain;
                0.40 => ldDlyWet.gain;
                setRevMix(revMixBase * 2.0);
            }
        }

        if(fxType == 0 && energy >= 2 && motifGenerated && phraseBar == 12 && formPass != 3 && transition == 0 && !introActive) {
            (seed * 7 + stepCount / 320) % 5 => int fxRoll;
            if(fxRoll <= 1) {
                fxRoll + 1 => fxType;
                0 => fxBar;
                4 => fxLen;
            }
        }
        if(fxType > 0) {
            fxBar + 1 => fxBar;
            if(fxBar > fxLen) {
                0 => fxType; 0 => fxBar;
                0.0 => padFxOff;
            }
        }
        if(fxType == 0 && !introActive) {
            if(rvFb[0].gain() > revFbBase + 0.01) {
                rvFb[0].gain() * 0.95 + revFbBase * 0.05 => float rfb; setRevFb(rfb);
            }
            if(padFL.Q() > 1.9) padSetQ(padFL.Q() * 0.92 + 1.8 * 0.08);
            if(ldDlyFb.gain() > 0.46) ldDlyFb.gain() * 0.95 + 0.45 * 0.05 => ldDlyFb.gain;
            if(ldDlyWet.gain() > 0.31) ldDlyWet.gain() * 0.93 + 0.30 * 0.07 => ldDlyWet.gain;
            getRevMix() * 0.95 + revMixBase * 0.05 => float rm; setRevMix(rm);
        }
    }

    20.0 => float hpfT;
    if(introActive) {
        ((introBar - 1) * 16 + s) / (introLen * 16.0) => float ip;
        2500.0 * (1.0 - ip) * (1.0 - ip) + 20.0 => hpfT;
    } else if(fxType == 1) {
        ((fxBar - 1) * 16 + s) / (fxLen * 16.0) => float fp;
        20.0 + fp * fp * 2000.0 => hpfT;
    } else if(fxType == 2) {
        ((fxBar - 1) * 16 + s) / (fxLen * 16.0) => float fp;
        padSetQ(1.8 + fp * 6.0);
        fp * 800.0 => padFxOff;
        setRevMix(revMixBase * (1.0 + fp * 1.5));
        setRevFb(revFbBase + fp * 0.14);
    } else if(fxType == 3) {
        ((fxBar - 1) * 16 + s) / (fxLen * 16.0) => float fp;
        0.45 + fp * 0.25 => ldDlyFb.gain;
        0.30 + fp * 0.20 => ldDlyWet.gain;
    }
    hpfT => hpfTarget;

    (phraseBar * 16 + s) / 256.0 => float arcP;
    350.0 + 650.0 * arcP => bassFiltTarget;
    500.0 + 900.0 * arcP => stabFBase;
    if(formPass == 4) 250.0 +=> bassFiltTarget;
    if(formPass == 3) 350.0 + 1200.0 * arcP => ldFiltTarget;
    else if(formPass == 4) 1500.0 + 2500.0 * arcP => ldFiltTarget;
    else 450.0 + 2800.0 * arcP * arcP => ldFiltTarget;

    transitionStep + 1 => transitionStep;

    0 => int kickMuted;
    0 => int hatFill;
    3 => int dl;
    if(motifGenerated) drumLvl[phraseBar] => dl;

    if(transition == 2) {
        1 => kickMuted;
        0.07 + transitionStep * 0.0005 => float rGain;
        if(rGain > 0.12) 0.12 => rGain;
        rGain => riserG.gain;
        500.0 + transitionStep * 80.0 => riserFreqTarget;
        if(riserFreqTarget > 12000.0) 12000.0 => riserFreqTarget;
        if(transitionBars <= 1 && s >= 8) 1 => hatFill;
    } else if(transition == 3) {
        0 => transition;
        0 => riserG.gain;
        0.5 => impactG.gain;
        50.0 => impactOsc.freq;
        0.9 => impactOsc.gain;
        if(s == 0) {
            spork ~ kickHit(1.25);
            0.3 => kickClick.gain;
            kickClickEnv.keyOn();
        }
    }

    if(!kickMuted && dl >= 2 && kPat[energy][s]) {
        0.5 + 0.5 * (kickVel[s] + jitter(seed * 7919 + stepCount * 31 + 1)) => float kVel;
        spork ~ kickHit(kVel);
        kVel * 0.3 => kickClick.gain;
        kickClickEnv.keyOn();
    }

    if(hatFill) {
        (s $ float) / 16.0 => float fillVel;
        hatC(0.03 + 0.07 * fillVel);
        if(s % 2 == 0) hatO(0.05);
    } else {
        if(dl >= 1 && chPat[energy][s]) hatC(0.05 + 0.09 * (hatVel[s] + jitter(seed * 7919 + stepCount * 31 + 2)));
        if(dl >= 3 && ohPat[energy][s]) hatO(0.03 + 0.04 * (hatVel[s] + jitter(seed * 7919 + stepCount * 31 + 3)));
    }

    if(dl >= 3 && clpPat[energy][s]) clap(0.08 * CLAPX);
    if(dl == 1 && s % 8 == 0 && motifGenerated) ride(0.05);

    if(energy >= 2 && dl >= 3) {
        (seed + phraseBar * 7) % 8 => int drumVar;
        if(drumVar < 3 && s == 7 && !chPat[energy][s]) hatC(0.02);
        if(drumVar >= 6 && s == 3 && !ohPat[energy][s]) hatO(0.015);
    }

    if(drumFill > 0 && energy >= 1 && dl >= 2) {
        if(drumFill == 2) {
            if(s >= 2 && !chPat[energy][s]) hatC(0.03 + (s $ float) / 16.0 * 0.06);
            if(s >= 8 && s % 2 == 0 && !clpPat[energy][s]) clap((0.04 + (s $ float) / 16.0 * 0.04) * CLAPX);
            if(s >= 12 && !ohPat[energy][s]) hatO(0.03 + (s - 12) / 4.0 * 0.04);
        } else {
            if(s >= 12 && !chPat[energy][s]) hatC(0.04 + (s - 12) / 4.0 * 0.05);
            if(s == 14 && !clpPat[energy][s]) clap(0.04 * CLAPX);
        }
    }

    0 => int arrLevel;
    if(motifGenerated) arrangement[phraseBar] => arrLevel;
    if(energy < 2) { if(arrLevel > 1) 1 => arrLevel; }
    arrLevel => curArr;

    if(energy >= 1 && arrLevel >= 1 && motifGenerated) {
        bassLine[phraseStep % PHRASE_LEN] => int bDeg;
        if(energy == 1 && s % 8 != 2) REST => bDeg;
        if(bDeg != REST) {
            chordShift(chordRoot) => int bcs;
            bDeg + bcs => bDeg;
            if(s % 4 == 2) snapChord(bDeg, bcs) => bDeg;
            note(bDeg, 3) => int bMidi;
            while(bMidi < 29) bMidi + 12 => bMidi;
            while(bMidi > 47) bMidi - 12 => bMidi;
            Std.mtof(bMidi) => bassOsc.freq;
            bassOsc.freq() * 1.003 => bassOsc2.freq;
            bassOsc.freq() * 2.0 => bassOsc3.freq;
            if(s % 8 == 2) 1200.0 => bassFEnvAmt; else 700.0 => bassFEnvAmt;
            bassFEnv.keyOn();
            0.8 + 0.2 * (s == 2 || s == 10) + jitter(seed * 7919 + stepCount * 31 + 4) => float bv;
            0.18 * bv => bassG.gain;
            bassEnv.keyOn();
        }
    }

    if(energy >= 2 && arrLevel >= 2 && dl >= 2 && motifGenerated && stabPat[(seed / 19) % 4][s]) {
        0.8 + jitter(seed * 7919 + stepCount * 31 + 6) => float sv;
        if(arrLevel >= 3) sv * 0.7 => sv;
        stabHit(chordShift(chordRoot), sv * STABX);
    }

    if(s == 0 && arrLevel >= 2) {
        chordShift(chordRoot) => int pRoot;
        if(pRoot != padLastDeg) {
            pRoot => padLastDeg;
            spork ~ padChange(pRoot);
        }
        phraseBar % 4 => int barInChord;
        if(barInChord < 2) 0.04 => padGainTarget;
        else if(barInChord == 2) 0.08 => padGainTarget;
        else 0.03 => padGainTarget;
        if(energy >= 3) padGainTarget * 1.3 => padGainTarget;
        padGainTarget * 1.6 => padGainTarget;
        if(energy >= 2 && dl >= 2) padGainTarget * 0.7 => padGainTarget;
        600.0 + barInChord * 150.0 => padFiltTarget;
    } else if(arrLevel < 2) {
        0.0 => padGainTarget;
        REST => padLastDeg;
    }

    if(motifGenerated && arrLevel >= 3) {
        if(phraseStep == 0) planVariation();
        phraseStep => int ps;
        phraseBar / 4 => int motifRep;
        motif[ps] => int deg;
        0 => int approach;
        if(motifRep == 1 && ps == dropAt) REST => deg;
        if(motifRep == 3 && deg == REST && ps % 8 != 0 && ps < 63) {
            motif[ps + 1] => int nxt;
            if(nxt != REST && (seed + phraseRepeat * 5 + ps) % 3 == 0) {
                nxt - 1 => deg;
                1 => approach;
            }
        }
        if(deg != REST) {
            chordShift(chordRoot) => int lcs;
            deg + lcs => deg;
            if(!approach && (ps % 8 == 0 || leadGap(ps) >= 4)) snapChord(deg, lcs) => deg;
            note(deg, 5) => int ldMidi;
            if(formPass == 4 && ldMidi <= 79) ldMidi + 12 => ldMidi;
            if(motifRep == 2 && ps == peakAt && ldMidi <= 79) ldMidi + 12 => ldMidi;
            Std.mtof(ldMidi) => ldOsc1.freq;
            ldOsc1.freq() * (1.0025 + 0.001 * ldDrift.last()) => ldOsc2.freq;
            ldOsc1.freq() * 0.5 => ldOsc3.freq;
            ps % 16 => int localStep;
            0.04 => float ldVel;
            if(localStep % 4 == 0) 0.09 => ldVel;
            else if(localStep % 2 == 0) 0.06 => ldVel;
            if(ps >= 32 && ps < 48) ldVel * 1.2 => ldVel;
            if(ps >= 48) ldVel * 0.75 => ldVel;
            if(approach) ldVel * 0.7 => ldVel;
            ldVel * (1.0 + 2.0 * jitter(seed * 7919 + stepCount * 31 + 5)) => ldVel;
            if(localStep % 4 == 0) 2200.0 => ldFEnvAmt; else 1200.0 => ldFEnvAmt;
            ldFEnv.keyOn();
            ldVel * LDX => ldDry.gain;
            ldEnv.keyOn();
        } else if(phraseStep % 2 == 0) {
            ldEnv.keyOff();
        }
    } else if(arrLevel < 3) {
        ldEnv.keyOff();
    }

    if(motifGenerated) {
        phraseStep + 1 => phraseStep;
        if(phraseStep >= PHRASE_LEN) 0 => phraseStep;
    }

    stepDur => dur thisStepDur;
    if(s % 2 == 0) {
        stepDur * 2.0 * swingAmt => thisStepDur;
    } else {
        stepDur * 2.0 * (1.0 - swingAmt) => thisStepDur;
    }
    thisStepDur => now;

    stepCount + 1 => stepCount;
}
