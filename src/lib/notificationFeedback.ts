type FeedbackWindow = Window & { webkitAudioContext?: typeof AudioContext };
let audioContext: AudioContext | null = null;
let unlockInstalled = false;
let activeCallTimer: number | null = null;
let activeCallOscillators: OscillatorNode[] = [];
let lastFeedbackAt = new Map<string, number>();

function getAudioContext() {
  if (typeof window === "undefined") return null;
  const AudioContextClass = window.AudioContext || (window as FeedbackWindow).webkitAudioContext;
  if (!AudioContextClass) return null;
  audioContext ||= new AudioContextClass();
  return audioContext;
}

export function unlockNotificationFeedback() {
  if (typeof window === "undefined" || unlockInstalled) return;
  unlockInstalled = true;
  const unlock = () => {
    const context = getAudioContext();
    if (context?.state === "suspended") void context.resume().catch(() => undefined);
  };
  window.addEventListener("pointerdown", unlock, { passive: true });
  window.addEventListener("touchstart", unlock, { passive: true });
  window.addEventListener("keydown", unlock);
  unlock();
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
  const ring = () => {
    tone(660, 320, 0.16);
    window.setTimeout(() => tone(880, 320, 0.16), 390);
    if (typeof navigator !== "undefined" && typeof navigator.vibrate === "function") {
      try { navigator.vibrate([350, 180, 350]); } catch { /* Vibration is optional on this device. */ }
    }
  };
  ring();
  activeCallTimer = window.setInterval(ring, 1800);
}

export function stopIncomingCallAlert() {
  if (typeof window !== "undefined" && activeCallTimer !== null) window.clearInterval(activeCallTimer);
  activeCallTimer = null;
  if (typeof navigator !== "undefined" && typeof navigator.vibrate === "function") {
    try { navigator.vibrate(0); } catch { /* Vibration is optional on this device. */ }
  }
}
