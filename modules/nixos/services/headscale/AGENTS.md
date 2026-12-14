# Headscale

Headscale 0.29.8 fixes peer capability-version reporting required by Tailscale 1.106+ in mixed-version tailnets. Older Headscale can leave discovery pings working while WireGuard handshakes and normal traffic fail; preserve this fix when changing the package pin. See https://github.com/juanfont/headscale/releases/tag/v0.29.8.
