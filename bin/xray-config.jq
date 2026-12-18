. as $config
| .servers | to_entries as $servers
| {
    log: {loglevel: "error"},
    inbounds: [$servers[] | {
      tag: ("in-" + .value.id),
      listen: "127.0.0.1",
      port: ($config.socks_base_port + .key),
      protocol: "socks",
      settings: {auth: "noauth", udp: false}
    }],
    outbounds: (
      [{tag: "blocked", protocol: "blackhole"}]
      + [$servers[] | .value.outbound + {tag: ("out-" + .value.id)}]
    ),
    routing: {
      rules: [$servers[] | {
        type: "field",
        inboundTag: [("in-" + .value.id)],
        outboundTag: ("out-" + .value.id)
      }]
    }
  }
