def integer($min; $max):
  type == "number" and . == floor and . >= $min and . <= $max;

def alphanum:
  (. >= 48 and . <= 57) or (. >= 65 and . <= 90) or (. >= 97 and . <= 122);

def valid_id:
  type == "string" and length > 0 and length <= 63
  and (explode | (.[0] | alphanum) and all(.[]; alphanum or IN(45, 46, 95)));

def valid_url:
  type == "string" and startswith("https://")
  and (explode | all(.[]; . > 32 and (IN(35, 92, 127) | not)))
  and (ltrimstr("https://") | split("/")[0] | split("?")[0] |
    length > 0 and (contains("@") | not));

def valid:
  type == "object"
  and (.probe_url | valid_url)
  and (.expected_http_code | integer(100; 599))
  and (.request_timeout | integer(1; 120))
  and (.startup_timeout | integer(2; 60))
  and ((.stale_after // 900) | integer(60; 86400))
  and (.socks_base_port | integer(1024; 65535))
  and (.servers | type == "array" and length > 0)
  and (.socks_base_port + (.servers | length) - 1 <= 65535)
  and all(.servers[];
    type == "object"
    and (.id | valid_id)
    and (.name | type == "string" and length > 0 and length <= 120
      and (explode | all(.[]; . >= 32 and (. < 127 or . > 159))))
    and (.outbound | type == "object"
      and (.protocol | IN("vless", "vmess", "trojan", "shadowsocks", "socks", "http", "wireguard", "hysteria", "hysteria2"))
      and (.settings | type == "object")
      and .proxySettings == null
      and .streamSettings.sockopt.dialerProxy == null))
  and ((.servers | map(.id) | unique | length) == (.servers | length));

if length == 1 and (.[0] | valid) then .[0] else error("invalid configuration; see README.md") end
