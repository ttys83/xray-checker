# This module uses jq built-ins available in OpenWrt's regex-free jq build.
def cut($separator):
  index($separator) as $at
  | if $at == null then [., null] else [.[0:$at], .[$at + 1:]] end;

def digit: . >= 48 and . <= 57;
def hex:
  if digit then . - 48
  elif . >= 65 and . <= 70 then . - 55
  elif . >= 97 and . <= 102 then . - 87
  else error("invalid percent escape")
  end;

def utf8_byte($byte):
  if .left > 0 then
    if $byte < 128 or $byte > 191 then error("invalid UTF-8 escape") else
      .code = (.code * 64 + $byte - 128) | .left -= 1
      | if .left != 0 then .
        elif .code < .minimum or .code > 1114111 or (.code >= 55296 and .code <= 57343)
        then error("invalid UTF-8 escape")
        else .chars += [.code]
        end
    end
  elif $byte < 128 then .chars += [$byte]
  elif $byte >= 194 and $byte <= 223 then .left = 1 | .code = ($byte - 192) | .minimum = 128
  elif $byte >= 224 and $byte <= 239 then .left = 2 | .code = ($byte - 224) | .minimum = 2048
  elif $byte >= 240 and $byte <= 244 then .left = 3 | .code = ($byte - 240) | .minimum = 65536
  else error("invalid UTF-8 escape")
  end;

def decode:
  reduce (explode[]) as $char ({chars: [], left: 0, escape: 0};
    if .escape == 1 then .high = ($char | hex) | .escape = 2
    elif .escape == 2 then .escape = 0 | utf8_byte(.high * 16 + ($char | hex))
    elif $char == 37 then .escape = 1
    elif .left != 0 then error("incomplete UTF-8 escape")
    else .chars += [$char]
    end)
  | if .escape != 0 or .left != 0 then error("incomplete URL escape") else .chars | implode end;

def port:
  if length > 0 and length <= 5 and (explode | all(.[]; digit)) then
    tonumber | if . >= 1 and . <= 65535 then . else error("port is out of range") end
  else error("expected a numeric port")
  end;

def endpoint:
  if startswith("[") then
    .[1:] | cut("]") as [$address, $suffix]
    | if ($address | contains(":")) and ($suffix != null and ($suffix | startswith(":"))) then
        {address: $address, port: ($suffix[1:] | port)}
      else error("invalid IPv6 endpoint")
      end
  else
    cut(":") as [$address, $suffix]
    | if ($address | length > 0) and $suffix != null then
        {address: $address, port: ($suffix | port)}
      else error("expected a host and port")
      end
  end
  | if (.address | explode | all(.[]; digit or (. >= 65 and . <= 90)
        or (. >= 97 and . <= 122) or IN(45, 46, 58, 95))) then .
    else error("invalid endpoint host")
    end;

def query:
  if . == null or . == "" then {}
  else reduce (split("&")[] | cut("=") | map(if . == null then "" else decode end)) as [$key, $value] ({};
    if has($key) then error("duplicate VLESS parameter")
    elif $key == "" then error("empty VLESS parameter")
    else .[$key] = $value
    end)
  end;

def strings($fields):
  with_entries(select(.key as $key | $fields | has($key)) | .key = $fields[.key]);

def allowed_keys($keys):
  all(keys_unsorted[]; . as $key | $keys | index($key) != null);

def transport($network):
  if $network == "xhttp" then
    {xhttpSettings: (strings({host:"host", path:"path", mode:"mode"})
      + if has("extra") then
          {extra: (.extra | (try fromjson catch null)
            | if type == "object" then . else error("invalid XHTTP extra") end)}
        else {} end)}
  elif $network == "ws" then {wsSettings: strings({host:"host", path:"path"})}
  elif $network == "httpupgrade" then {httpupgradeSettings: strings({host:"host", path:"path"})}
  elif $network == "grpc" then
    if (.mode // "gun") | IN("gun", "multi") then
      {grpcSettings: (strings({serviceName:"serviceName", authority:"authority"})
        + {multiMode: (.mode == "multi")})}
    else error("unsupported gRPC mode")
    end
  else {}
  end;

def security_settings($security):
  if $security == "tls" then
    {tlsSettings: (strings({sni:"serverName", fp:"fingerprint", ech:"echConfigList",
      pcs:"pinnedPeerCertSha256", vcn:"verifyPeerCertByName"})
      + if (.alpn // "") != "" then {alpn: (.alpn | split(","))} else {} end)}
  elif $security == "reality" then
    if (.pbk // "") == "" then error("REALITY requires pbk") else
      {realitySettings: strings({sni:"serverName", fp:"fingerprint", pbk:"password",
        sid:"shortId", spx:"spiderX", pqv:"mldsa65Verify"})}
    end
  else {}
  end;

def vless($index):
  ltrimstr("vless://") | cut("#") as [$link, $label]
  | ($link | cut("?")) as [$authority, $query]
  | ($authority | cut("@")) as [$user, $destination]
  | ($user | decode) as $id
  | if $id == "" or ($id | explode | any(.[]; . <= 32 or IN(58, 64, 127))) or $destination == null
    then error("expected an account ID and endpoint") else . end
  | ($destination | endpoint) as $server
  | ($query | query) as $params
  | ($params.type // "tcp" | if . == "splithttp" then "xhttp" elif . == "raw" then "tcp" else . end) as $network
  | ($params.security // "none") as $security
  | (if $network == "xhttp" then ["host", "path", "mode", "extra"]
     elif $network | IN("ws","httpupgrade") then ["host", "path"]
     elif $network == "grpc" then ["serviceName", "authority", "mode"]
     elif $network == "tcp" and ($params.headerType // "none") == "none" then ["headerType"]
     else error("unsupported VLESS transport")
     end) as $transport_keys
  | (if $security == "tls" then ["sni", "fp", "alpn", "ech", "pcs", "vcn", "allowInsecure"]
     elif $security == "reality" then ["sni", "fp", "pbk", "sid", "spx", "pqv"]
     elif $security == "none" then []
     else error("unsupported VLESS security")
     end) as $security_keys
  | if ($params | allowed_keys(["type", "security", "encryption", "flow"] + $transport_keys + $security_keys) | not)
    then error("unsupported VLESS option") else . end
  | if ($params.allowInsecure // "0") | IN("0", "false", "") then . else error("insecure TLS options are unsupported") end
  | {
      id: ("vless-" + ($index | tostring)),
      name: (if ($label // "") == "" then $server.address else $label | decode end),
      outbound: {
        protocol: "vless",
        settings: {vnext: [$server + {users: [{
          id: $id, encryption: ($params.encryption // "none")
        } + ($params | strings({flow:"flow"}))]}]},
        streamSettings: ({network: $network, security: $security}
          + ($params | transport($network) + security_settings($security)))
      }
    };
