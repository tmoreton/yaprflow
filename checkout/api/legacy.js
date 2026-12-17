// Never forward a private query string from an old receipt or recovery link.
export function GET() {
  return new Response(null, {
    status: 303,
    headers: {
      Location: '/#download',
      'Cache-Control': 'private, no-store',
      'Referrer-Policy': 'no-referrer',
      'Set-Cookie': '__Host-yaprflow-purchase=; Path=/; Max-Age=0; Secure; HttpOnly; SameSite=Lax',
    },
  });
}

export const HEAD = GET;
