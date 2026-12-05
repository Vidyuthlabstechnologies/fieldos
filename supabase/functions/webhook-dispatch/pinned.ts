// One HTTPS POST sent to an address we already checked.
//
// fetch() looks the host name up again on its own, so a DNS answer that
// changes between our check and the send (DNS rebinding) could aim the
// request at a private address. Here the TCP connection goes to the checked
// address, and TLS still verifies the certificate for the real host name.
// No redirects, no keep-alive, and only the status line is read.

const MAX_HEAD = 16 * 1024;

export type Pinned = { status: number };

/** POSTs [body] to [url] over a connection to one of [addrs], tried in order. */
export async function pinnedPost(
  url: string,
  addrs: string[],
  init: { headers: Record<string, string>; body: string; signal: AbortSignal },
  tls: { caCerts?: string[] } = {},
): Promise<Pinned> {
  const u = new URL(url);
  const port = u.port ? Number(u.port) : 443;
  let lastError: unknown = new Error("no address");
  for (const addr of addrs) {
    let conn: Deno.Conn | null = null;
    const abort = () => {
      try {
        conn?.close();
      } catch { /* already closed */ }
    };
    init.signal.addEventListener("abort", abort, { once: true });
    try {
      init.signal.throwIfAborted();
      const raw = await Deno.connect({ hostname: addr, port });
      conn = raw;
      const secure = await Deno.startTls(raw, { hostname: u.hostname, caCerts: tls.caCerts });
      conn = secure;
      const bytes = new TextEncoder().encode(init.body);
      const head = [
        `POST ${u.pathname}${u.search} HTTP/1.1`,
        `Host: ${u.host}`,
        ...Object.entries(init.headers).map(([k, v]) => `${k}: ${v.replace(/[\r\n]/g, " ")}`),
        `Content-Length: ${bytes.length}`,
        "Connection: close",
        "",
        "",
      ].join("\r\n");
      await secure.write(new TextEncoder().encode(head));
      let sent = 0;
      while (sent < bytes.length) sent += await secure.write(bytes.subarray(sent));
      const buf = new Uint8Array(MAX_HEAD);
      let have = 0;
      let text = "";
      while (have < buf.length && !text.includes("\r\n")) {
        const n = await secure.read(buf.subarray(have));
        if (n === null) break;
        have += n;
        text = new TextDecoder().decode(buf.subarray(0, have));
      }
      const m = /^HTTP\/1\.[01] (\d{3})/.exec(text);
      if (!m) throw new Error("bad answer");
      return { status: Number(m[1]) };
    } catch (e) {
      lastError = e;
      if (init.signal.aborted) throw init.signal.reason;
    } finally {
      init.signal.removeEventListener("abort", abort);
      abort();
    }
  }
  throw lastError;
}

/** True when this runtime has no raw sockets, so the caller may fall back to fetch(). */
export function socketsMissing(e: unknown): boolean {
  return e instanceof Deno.errors.NotSupported || e instanceof Deno.errors.PermissionDenied ||
    (e instanceof TypeError && /not a function|undefined/.test(String((e as Error).message)));
}
