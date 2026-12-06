/**
 * Front-camera photo taken right before a check-in completes, so the staff can see who held the phone.
 * Best effort: any failure (no front camera, permission, timeout) resolves to null and the server flags
 * the attendance NO_SELFIE. The rear (QR) camera must already be stopped: iOS cannot run two cameras.
 */
const SETTLE_MS = 600;     // let exposure / white balance settle before grabbing the frame
const MAX_WIDTH = 640;

export async function captureSelfie(video: HTMLVideoElement, timeoutMs = 4000): Promise<Blob | null> {
  if (typeof navigator === 'undefined' || !navigator.mediaDevices?.getUserMedia) return null;
  let stream: MediaStream | null = null;
  let timer: ReturnType<typeof setTimeout> | null = null;
  const timeout = new Promise<null>(r => { timer = setTimeout(() => r(null), timeoutMs); });
  const shot = (async (): Promise<Blob | null> => {
    stream = await navigator.mediaDevices.getUserMedia({
      audio: false,
      video: { facingMode: { ideal: 'user' }, width: { ideal: 1280 }, height: { ideal: 720 } },
    });
    video.srcObject = stream;
    video.playsInline = true;
    video.muted = true;
    await video.play();
    await new Promise(r => setTimeout(r, SETTLE_MS));
    if (!video.videoWidth || !video.videoHeight) return null;
    const w = Math.min(MAX_WIDTH, video.videoWidth);
    const h = Math.round(video.videoHeight * (w / video.videoWidth));
    const canvas = document.createElement('canvas');
    canvas.width = w;
    canvas.height = h;
    const ctx = canvas.getContext('2d');
    if (!ctx) return null;
    ctx.drawImage(video, 0, 0, w, h);
    return await new Promise<Blob | null>(r => canvas.toBlob(b => r(b), 'image/jpeg', 0.7));
  })().catch(() => null);
  try {
    return await Promise.race([shot, timeout]);
  } finally {
    if (timer) clearTimeout(timer);
    // The stream may still be opening after a timeout: stop it whenever it arrives.
    void shot.finally(() => {
      (stream as MediaStream | null)?.getTracks().forEach(t => t.stop());
      video.srcObject = null;
    });
  }
}
