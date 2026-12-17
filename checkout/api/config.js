export function GET() {
  return Response.json({ voiceDemoAvailable: Boolean(process.env.OPENAI_API_KEY?.trim()) }, {
    headers: { 'Cache-Control': 'no-store' },
  });
}
