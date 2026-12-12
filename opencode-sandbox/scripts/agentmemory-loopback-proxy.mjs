#!/usr/bin/env node
// agentmemory 0.9.35+ refuses to send AGENTMEMORY_SECRET over plain HTTP to a
// host that is not loopback. Inside the sandbox the host server is only
// reachable as host.docker.internal, so the image entrypoint exposes it on the
// sandbox loopback and AGENTMEMORY_URL points at 127.0.0.1.
//
//   AGENTMEMORY_FORWARD_LISTEN_HOST  default 127.0.0.1
//   AGENTMEMORY_FORWARD_LISTEN_PORT  default 3111
//   AGENTMEMORY_FORWARD_TARGET_HOST  default host.docker.internal
//   AGENTMEMORY_FORWARD_TARGET_PORT  default 3111
import net from "node:net";

const listenHost = process.env.AGENTMEMORY_FORWARD_LISTEN_HOST || "127.0.0.1";
const listenPort = Number(process.env.AGENTMEMORY_FORWARD_LISTEN_PORT || 3111);
const targetHost = process.env.AGENTMEMORY_FORWARD_TARGET_HOST || "host.docker.internal";
const targetPort = Number(process.env.AGENTMEMORY_FORWARD_TARGET_PORT || 3111);

const server = net.createServer((client) => {
  client.on("error", () => {});
  const upstream = net.connect({ host: targetHost, port: targetPort });
  upstream.on("error", () => client.destroy());
  client.on("close", () => upstream.destroy());
  client.pipe(upstream).pipe(client);
});

server.on("error", (err) => {
  console.error(`[agentmemory-forward] ${err.message}`);
  process.exitCode = 1;
});

server.listen(listenPort, listenHost, () => {
  console.error(
    `[agentmemory-forward] ${listenHost}:${listenPort} -> ${targetHost}:${targetPort}`,
  );
});
