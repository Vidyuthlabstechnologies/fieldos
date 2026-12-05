import { assertEquals, assertRejects } from "@std/assert";

import { pinnedPost } from "./pinned.ts";

// A throwaway CA-less self-signed cert for hook.test, generated per run.
async function cert(): Promise<{ cert: string; key: string }> {
  const dir = await Deno.makeTempDir();
  const c = new Deno.Command("openssl", {
    args: [
      "req",
      "-x509",
      "-newkey",
      "rsa:2048",
      "-nodes",
      "-keyout",
      `${dir}/k.pem`,
      "-out",
      `${dir}/c.pem`,
      "-days",
      "1",
      "-subj",
      "/CN=hook.test",
      "-addext",
      "subjectAltName=DNS:hook.test",
      "-addext",
      "basicConstraints=critical,CA:FALSE",
    ],
    stderr: "null",
  });
  await c.output();
  return { cert: await Deno.readTextFile(`${dir}/c.pem`), key: await Deno.readTextFile(`${dir}/k.pem`) };
}

Deno.test("posts to the pinned address, verifying the real host name", async () => {
  const { cert: c, key } = await cert();
  const got: string[] = [];
  const server = Deno.serve({ port: 0, hostname: "127.0.0.1", cert: c, key, onListen() {} }, async (req) => {
    got.push(`${req.headers.get("host")}|${req.headers.get("x-a")}|${await req.text()}`);
    return new Response("ok", { status: 202 });
  });
  const port = (server.addr as Deno.NetAddr).port;
  try {
    const r = await pinnedPost(`https://hook.test:${port}/p?q=1`, ["127.0.0.1"], {
      headers: { "x-a": "b" },
      body: '{"n":1}',
      signal: AbortSignal.timeout(5000),
    }, { caCerts: [c] });
    assertEquals(r.status, 202);
    assertEquals(got, [`hook.test:${port}|b|{"n":1}`]);
    // A certificate for another name is refused.
    await assertRejects(() =>
      pinnedPost(`https://other.test:${port}/`, ["127.0.0.1"], {
        headers: {},
        body: "{}",
        signal: AbortSignal.timeout(5000),
      }, { caCerts: [c] })
    );
  } finally {
    await server.shutdown();
  }
});
