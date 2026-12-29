# fga2235-plus

Web UI enhancements and tuning for the Technicolor FGA2235 (GCNT-R) router. Unofficial, made for firmware 19.5.1031, needs root access.

- **New interface**: left menu, one page per topic, settings edited in place instead of in dialogs, no page reloads; the stock view stays under Classic view
- **System Status**: CPU, RAM, connection table, uptime, also live in the header
- **DNS Status**: live response times, DNS servers, Telekom DNS switch, rebind protection
- **Optical Signal**: signal levels, module temperature, alarms
- **Traffic**: live WAN graph, connections and speed per device
- **History**: one week of speed, optical signal and internet outages, collected on the router
- **Services**: switches for optional services, status of the essential ones
- **Telekom Hotspot**: on/off switch for the hidden public hotspot
- **DuckDNS**: easy setup for IPv4 and IPv6, reports a refused token
- **Dark theme**: graphite with steel blue
- **Wi-Fi password fix**: the stock Wireless dialog could save the encrypted password as the real one
- **Larger connection table** and shorter UDP timeouts
- **Engineer pages** opened to the admin user

`files/` mirrors the paths on the router. `config/` holds the needed settings in `uci batch` format. The history needs its service: `chmod +x /etc/init.d/xhistory && /etc/init.d/xhistory enable && /etc/init.d/xhistory start`.

Use at your own risk. The additions are licensed under GPL-3.0; modified stock files remain the property of their owners.
