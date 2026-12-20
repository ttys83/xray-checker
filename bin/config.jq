include "vless";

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

def ltrim_chars:
  until(length == 0 or (.[0] | IN(9, 10, 13, 32, 65279) | not); .[1:]);

def trim_config:
  explode | ltrim_chars | reverse | ltrim_chars | reverse | implode;

def defaults:
  {probe_url: "https://connectivitycheck.gstatic.com/generate_204", expected_http_code: 204,
   request_timeout: 8, startup_timeout: 10, stale_after: 900, socks_base_port: 18080};

def load_text:
  reduce (split("\n") | to_entries[]) as $line ({options: {}, servers: []};
    ($line.key + 1) as $number
    | ($line.value | trim_config) as $value
    | if $value == "" or ($value | startswith("#")) then .
      elif $value | startswith("vless://") then
        (.servers | length + 1) as $index
        | .servers += [try ($value | vless($index)) catch
          error("line \($number): invalid or unsupported VLESS link")]
      else
        ($value | cut("=") | map(. // "" | trim_config)) as [$key, $setting]
        | if (defaults | has($key) | not) or $setting == "" or (.options | has($key))
          then error("line \($number): invalid or duplicate setting")
          else .options[$key] = (if $key == "probe_url" then $setting
            else try ($setting | tonumber) catch error("line \($number): expected a number") end)
          end
      end)
  | defaults + .options + {servers};

if (explode | ltrim_chars | .[0]) == 123 then
  (try fromjson catch error("invalid legacy JSON configuration")) | .source_format = "json"
else load_text | .source_format = "vless" end
| if valid then . else error("invalid configuration; see README.md") end
