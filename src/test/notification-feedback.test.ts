import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { startIncomingCallAlert, stopIncomingCallAlert, unlockIncomingCallRingtone } from "@/lib/notificationFeedback";

vi.mock("@/assets/AgriCapital - Investir la terre..mp3", () => ({ default: "/ringtone.mp3" }));

class MockAudio {
  static instances: MockAudio[] = [];
  currentTime = 0;
  loop = false;
  muted = false;
  preload = "";
  volume = 1;
  paused = true;
  play = vi.fn(async () => { this.paused = false; });
  pause = vi.fn(() => { this.paused = true; });
  constructor(public src: string) { MockAudio.instances.push(this); }
}

describe("sonnerie des appels", () => {
  beforeEach(() => {
    MockAudio.instances.forEach((audio) => { audio.play.mockClear(); audio.pause.mockClear(); });
    vi.stubGlobal("Audio", MockAudio);
    vi.useFakeTimers();
  });
  afterEach(() => {
    stopIncomingCallAlert();
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });
  it("déverrouille le MP3 sans lecture audible", async () => {
    unlockIncomingCallRingtone();
    const audio = MockAudio.instances[0];
    expect(audio.src).toBe("/ringtone.mp3");
    expect(audio.muted).toBe(true);
    expect(audio.play).toHaveBeenCalledOnce();
    await Promise.resolve();
    expect(audio.paused).toBe(true);
    expect(audio.muted).toBe(false);
  });
  it("joue le MP3 en boucle et l'arrête à la fin de l'appel", () => {
    startIncomingCallAlert();
    const audio = MockAudio.instances[0];
    expect(audio.loop).toBe(true);
    expect(audio.play).toHaveBeenCalledOnce();
    stopIncomingCallAlert();
    expect(audio.pause).toHaveBeenCalled();
    expect(audio.currentTime).toBe(0);
  });
});
