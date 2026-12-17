export function updateVoiceDemoAvailability(document, available) {
  const button = document.getElementById('live-transcribe-button');
  const status = document.getElementById('live-transcribe-status');
  const transcript = document.getElementById('live-transcript');
  if (!button || !status || !transcript) return;
  const previous = button.dataset.demoAvailability;
  button.dataset.demoAvailability = available === true ? 'available' : available === false ? 'unavailable' : 'checking';
  // Keep an active session's Stop control and transcript intact during a config refresh.
  if (document.getElementById('live-transcriber')?.dataset.active === 'true') return;
  button.disabled = available !== true;
  if (available === true) {
    if (previous !== 'available') {
      status.textContent = 'Ready when you are';
      transcript.textContent = 'Your words will appear here as you speak.';
      transcript.dataset.empty = 'true';
    }
    return;
  }
  const message = available === false
    ? 'Live microphone demo is temporarily unavailable. Watch the app demonstration above.'
    : 'Checking live microphone demo availability…';
  status.textContent = message;
  transcript.textContent = message;
  transcript.dataset.empty = 'true';
}

export async function checkVoiceDemo(document, request = fetch) {
  try {
    const response = await request('/api/config', { cache: 'no-store', signal: AbortSignal.timeout(8000) });
    const available = response.ok && (await response.json()).voiceDemoAvailable === true;
    updateVoiceDemoAvailability(document, available);
  } catch {
    updateVoiceDemoAvailability(document, false);
  }
}

if (typeof document !== 'undefined') {
  const demo = document.querySelector('.browser-demo-disclosure');
  if (demo?.open) checkVoiceDemo(document);
  demo?.addEventListener('toggle', () => {
    if (demo.open) checkVoiceDemo(document);
  });
}
