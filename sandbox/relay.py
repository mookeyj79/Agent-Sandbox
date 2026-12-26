#!/usr/bin/env python3
"""Passes connections from the sandbox's network on to OpenCode's server, for share.sh.

The server listens on the sandbox's localhost, which a published port can't reach. It has to stay
there: OpenCode checks its server at the address it listens on, and for 0.0.0.0 that check goes
through sbx's HTTP proxy and fails (docs/sbx-cli.md, "Sharing OpenCode's server").

Usage: relay.py <port to listen on> <localhost port to pass on to>
"""
import asyncio
import sys


async def copy(reader, writer):
    try:
        while data := await reader.read(65536):
            writer.write(data)
            await writer.drain()
        if writer.can_write_eof():
            writer.write_eof()
    except OSError:
        writer.close()


async def main(listen, target):
    async def connected(reader, writer):
        try:
            up_reader, up_writer = await asyncio.open_connection("127.0.0.1", target)
        except OSError:
            writer.close()
            return
        await asyncio.gather(copy(reader, up_writer), copy(up_reader, writer))
        writer.close()
        up_writer.close()

    server = await asyncio.start_server(connected, "0.0.0.0", listen)
    print("listening", flush=True)   # share.sh waits for this
    async with server:
        await server.serve_forever()


asyncio.run(main(int(sys.argv[1]), int(sys.argv[2])))
