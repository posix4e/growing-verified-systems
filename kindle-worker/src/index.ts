interface Env {
  EMAIL: SendEmail;
  FROM_ADDRESS: string;
  KINDLE_ADDRESS: string;
  SEND_TOKEN: string;
}

// Kindle's own limit for emailed documents is 50 MB; Cloudflare's is 25 MiB
// per message including base64 overhead, so stay well under it.
const MAX_BYTES = 15 * 1024 * 1024;

function timingSafeEqual(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const x = enc.encode(a);
  const y = enc.encode(b);
  if (x.length !== y.length) return false;
  return crypto.subtle.timingSafeEqual(x, y);
}

export default {
  async fetch(req: Request, env: Env): Promise<Response> {
    const url = new URL(req.url);
    if (req.method !== "POST" || url.pathname !== "/send") {
      return new Response("not found", { status: 404 });
    }

    const auth = req.headers.get("authorization") ?? "";
    if (!env.SEND_TOKEN || !timingSafeEqual(auth, `Bearer ${env.SEND_TOKEN}`)) {
      return new Response("unauthorized", { status: 401 });
    }

    if (!env.KINDLE_ADDRESS) return new Response("KINDLE_ADDRESS not set", { status: 500 });

    const body = await req.arrayBuffer();
    if (body.byteLength === 0) return new Response("empty body", { status: 400 });
    if (body.byteLength > MAX_BYTES) return new Response("too large", { status: 413 });

    // Kindle names the document from the EPUB's own title metadata;
    // the filename is only a fallback.
    const name = (url.searchParams.get("name") ?? "book").replace(/[^\w.\- ]+/g, "_").slice(0, 100);

    try {
      await env.EMAIL.send({
        // The only recipient; set as a secret, never from the request.
        to: env.KINDLE_ADDRESS,
        from: env.FROM_ADDRESS,
        subject: name,
        text: "New build of the manuscript.",
        attachments: [
          {
            // Raw bytes: a string here is sent as literal text, not decoded.
            content: body,
            filename: `${name}.epub`,
            type: "application/epub+zip",
            disposition: "attachment",
          },
        ],
      } as unknown as Parameters<SendEmail["send"]>[0]);
    } catch (e) {
      return new Response(`send failed: ${(e as Error).message}`, { status: 502 });
    }
    return new Response("sent\n");
  },
} satisfies ExportedHandler<Env>;
