// Procedural Web Audio synthesizer for Mi-24 main rotor blade slap & turbine hum
export class HeliAudio {
  private ctx: AudioContext | null = null;
  private masterGain: GainNode | null = null;
  private rotorGain: GainNode | null = null;
  private rotorFilter: BiquadFilterNode | null = null;
  private lfoOsc: OscillatorNode | null = null;
  private lfoGain: GainNode | null = null;
  private turbineOsc: OscillatorNode | null = null;
  private turbineGain: GainNode | null = null;
  private started = false;
  muted = false;

  start(): void {
    if (this.started) {
      if (this.ctx?.state === 'suspended') {
        void this.ctx.resume();
      }
      return;
    }
    const AudioCtx = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
    if (!AudioCtx) return;

    const ctx = new AudioCtx();
    this.ctx = ctx;

    const master = ctx.createGain();
    master.gain.value = this.muted ? 0 : 0.28;
    master.connect(ctx.destination);
    this.masterGain = master;

    // White noise buffer looped through lowpass filter for aerodynamic rotor chop
    const bufLen = ctx.sampleRate * 2;
    const noiseBuf = ctx.createBuffer(1, bufLen, ctx.sampleRate);
    const data = noiseBuf.getChannelData(0);
    let lastOut = 0;
    for (let i = 0; i < bufLen; i++) {
      const white = Math.random() * 2 - 1;
      lastOut = (lastOut + 0.06 * white) / 1.06;
      data[i] = lastOut * 2.5;
    }

    const noiseSrc = ctx.createBufferSource();
    noiseSrc.buffer = noiseBuf;
    noiseSrc.loop = true;

    const filter = ctx.createBiquadFilter();
    filter.type = 'lowpass';
    filter.frequency.value = 180;
    filter.Q.value = 1.1;
    this.rotorFilter = filter;

    const rGain = ctx.createGain();
    rGain.gain.value = 0.4;
    this.rotorGain = rGain;

    // LFO modulating rotor chop at blade-pass frequency (12..22 Hz)
    const lfo = ctx.createOscillator();
    lfo.type = 'sine';
    lfo.frequency.value = 12;
    this.lfoOsc = lfo;

    const lfoAmp = ctx.createGain();
    lfoAmp.gain.value = 0.25;
    this.lfoGain = lfoAmp;

    lfo.connect(lfoAmp);
    lfoAmp.connect(rGain.gain);

    noiseSrc.connect(filter);
    filter.connect(rGain);
    rGain.connect(master);

    // Subtle turbine whine
    const turb = ctx.createOscillator();
    turb.type = 'sawtooth';
    turb.frequency.value = 160;
    this.turbineOsc = turb;

    const turbFilter = ctx.createBiquadFilter();
    turbFilter.type = 'lowpass';
    turbFilter.frequency.value = 420;

    const tGain = ctx.createGain();
    tGain.gain.value = 0.025;
    this.turbineGain = tGain;

    turb.connect(turbFilter);
    turbFilter.connect(tGain);
    tGain.connect(master);

    noiseSrc.start();
    lfo.start();
    turb.start();
    this.started = true;
  }

  update(col: number, crashed: boolean): void {
    if (!this.ctx || !this.started) return;
    const now = this.ctx.currentTime;
    const amp = crashed ? 0.06 : 0.35;
    if (this.lfoOsc) {
      this.lfoOsc.frequency.setTargetAtTime(12.0 + col * 10.0, now, 0.05);
    }
    if (this.rotorFilter) {
      this.rotorFilter.frequency.setTargetAtTime(160.0 + col * 160.0, now, 0.05);
    }
    if (this.rotorGain) {
      this.rotorGain.gain.setTargetAtTime(amp * (0.6 + col * 0.4), now, 0.05);
    }
    if (this.lfoGain) {
      this.lfoGain.gain.setTargetAtTime(amp * 0.45, now, 0.05);
    }
    if (this.turbineOsc) {
      this.turbineOsc.frequency.setTargetAtTime(160.0 + col * 60.0, now, 0.05);
    }
    if (this.turbineGain) {
      this.turbineGain.gain.setTargetAtTime(crashed ? 0.005 : 0.025 + col * 0.015, now, 0.05);
    }
  }

  setMuted(m: boolean): void {
    this.muted = m;
    if (this.masterGain && this.ctx) {
      this.masterGain.gain.setTargetAtTime(m ? 0 : 0.28, this.ctx.currentTime, 0.04);
    }
  }

  dispose(): void {
    if (this.ctx) {
      void this.ctx.close();
      this.ctx = null;
    }
    this.started = false;
  }
}
