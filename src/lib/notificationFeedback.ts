import ringtoneUrl from "@/assets/AgriCapital - Investir la terre..mp3";

type FeedbackWindow = Window & { webkitAudioContext?: typeof AudioContext };
let audioContext: AudioContext | null = null;
let unlockInstalled = false;
let activeCallTimer: number | null = null;
let callRingtone: HTMLAudioElement | null = null;
let fallbackCallTone = false;
const lastFeedbackAt = new Map<string, number>();

function getAudioContext() {
  if (typeof window === "undefined") return null;
  const AudioContextClass = window.AudioContext || (window as FeedbackWindow).webkitAudioContext;
  if (!AudioContextClass) return null;
  audioContext ||= new AudioContextClass();
  return audioContext;
}

function getCallRingtone() {
  if (typeof window === "undefined") return null;
  if (!callRingtone) {
    try {
      callRingtone = new Audio(ringtoneUrl);
      callRingtone.preload = "auto";
      callRingtone.loop = true;
      callRingtone.volume = 0.88;
    } catch {
      return null;
    }
  }
  return callRingtone;
}

export function unlockIncomingCallRingtone() {
  const audio = getCallRingtone();
  if (!audio) return;
  if (activeCallTimer !== null) {
    void audio.play().catch(() => { fallbackCallTone = true; });
    return;
  }
  audio.muted = true;
  void audio.play().then(() => {
    audio.pause();
    audio.currentTime = 0;
    audio.muted = false;
  }).catch(() => {
    audio.muted = false;
  });
}

export function unlockNotificationFeedback() {
  if (typeof window === "undefined" || unlockInstalled) return;
  unlockInstalled = true;
  const unlock = () => {
    const context = getAudioContext();
    if (context?.state === "suspended") void context.resume().catch(() => undefined);
    unlockIncomingCallRingtone();
  };
  window.addEventListener("pointerdown", unlock, { passive: true, once: true });
  window.addEventListener("touchstart", unlock, { passive: true, once: true });
  window.addEventListener("keydown", unlock, { once: true });
}

function tone(frequency: number, durationMs: number, volume = 0.12) {
  const context = getAudioContext();
  if (!context || context.state !== "running") return;
  const oscillator = context.createOscillator();
  const gain = context.createGain();
  oscillator.type = "sine";
  oscillator.frequency.value = frequency;
  gain.gain.setValueAtTime(0.0001, context.currentTime);
  gain.gain.exponentialRampToValueAtTime(volume, context.currentTime + 0.025);
  gain.gain.exponentialRampToValueAtTime(0.0001, context.currentTime + durationMs / 1000);
  oscillator.connect(gain);
  gain.connect(context.destination);
  oscillator.start();
  oscillator.stop(context.currentTime + durationMs / 1000 + 0.03);
}

function vibrateForIncomingCall() {
  if (typeof navigator !== "undefined" && typeof navigator.vibrate === "function") {
    try { navigator.vibrate([350, 180, 350]); } catch { /* Vibration is optional on this device. */ }
  }
}

function playFallbackCallTone() {
  tone(660, 320, 0.16);
  window.setTimeout(() => tone(880, 320, 0.16), 390);
}

export function playIncomingMessageAlert(eventId: string) {
  const now = Date.now();
  for (const [id, time] of lastFeedbackAt) if (now - time > 30000) lastFeedbackAt.delete(id);
  if (lastFeedbackAt.has(eventId)) return;
  lastFeedbackAt.set(eventId, now);
  unlockNotificationFeedback();
  tone(880, 150, 0.08);
  if (typeof navigator !== "undefined" && typeof navigator.vibrate === "function") {
    try { navigator.vibrate([80, 40, 80]); } catch { /* Vibration is optional on this device. */ }
  }
}

export function startIncomingCallAlert() {
  stopIncomingCallAlert();
  unlockNotificationFeedback();
  fallbackCallTone = false;
  const audio = getCallRingtone();
  if (audio) {
    audio.currentTime = 0;
    void audio.play().catch(() => {
      if (activeCallTimer !== null) {
        fallbackCallTone = true;
        playFallbackCallTone();
      }
    });
  } else {
    fallbackCallTone = true;
    playFallbackCallTone();
  }
  vibrateForIncomingCall();
  activeCallTimer = window.setInterval(() => {
    vibrateForIncomingCall();
    if (fallbackCallTone) playFallbackCallTone();
  }, 1800);
}

export function stopIncomingCallAlert() {
  if (typeof window !== "undefined" && activeCallTimer !== null) window.clearInterval(activeCallTimer);
  activeCallTimer = null;
  fallbackCallTone = false;
  const audio = getCallRingtone();
  if (audio) {
    audio.pause();
    audio.currentTime = 0;
  }
  if (typeof navigator !== "undefined" && typeof navigator.vibrate === "function") {
    try { navigator.vibrate(0); } catch { /* Vibration is optional on this device. */ }
  }
}


let outgoingCallTimer: number | null = null;
let outgoingCallActive = false;

function playOutgoingRingbackBurst() {
  const context = getAudioContext();
  if (!context) return;
  const play = () => {
    if (!outgoingCallActive || context.state !== "running") return;
    [440, 480].forEach((frequency) => {
      const oscillator = context.createOscillator();
      const gain = context.createGain();
      oscillator.type = "sine";
      oscillator.frequency.value = frequency;
      gain.gain.setValueAtTime(0.0001, context.currentTime);
      gain.gain.exponentialRampToValueAtTime(0.055, context.currentTime + 0.035);
      gain.gain.setValueAtTime(0.055, context.currentTime + 1.65);
      gain.gain.exponentialRampToValueAtTime(0.0001, context.currentTime + 1.8);
      oscillator.connect(gain);
      gain.connect(context.destination);
      oscillator.start();
      oscillator.stop(context.currentTime + 1.85);
    });
  };
  play();
}

export function startOutgoingCallAlert() {
  stopOutgoingCallAlert();
  outgoingCallActive = true;
  const context = getAudioContext();
  if (!context) return;
  const start = () => {
    if (!outgoingCallActive) return;
    playOutgoingRingbackBurst();
    outgoingCallTimer = window.setInterval(playOutgoingRingbackBurst, 4000);
  };
  if (context.state === "suspended") void context.resume().then(start).catch(() => undefined);
  else start();
}

export function stopOutgoingCallAlert() {
  outgoingCallActive = false;
  if (outgoingCallTimer !== null) window.clearInterval(outgoingCallTimer);
  outgoingCallTimer = null;
}

export function playCallUnavailableAlert() {
  stopOutgoingCallAlert();
  const context = getAudioContext();
  if (!context) return;
  const play = () => {
    tone(620, 180, 0.16);
    window.setTimeout(() => tone(480, 520, 0.16), 260);
  };
  if (context.state === "suspended") void context.resume().then(play).catch(() => undefined);
  else play();
}
