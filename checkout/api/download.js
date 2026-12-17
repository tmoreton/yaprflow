import { release } from '../lib/release.js';

export function GET() {
  return new Response(null, {
    status: 302,
    headers: {
      Location: release.url,
      'Cache-Control': 'no-store',
      'Referrer-Policy': 'no-referrer',
    },
  });
}

export const HEAD = GET;
