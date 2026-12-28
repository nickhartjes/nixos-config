# The `log` body for a site's access log (services.caddy.virtualHosts.*.logFormat).
# Behind the tunnel every request comes from 127.0.0.1, as nginx logged it;
# Caddy's JSON log would also store all request headers, so the ones that
# carry the visitor's address (Cloudflare's and any proxy's) or credentials
# are dropped. Kept 14 days (Caddy's default is 90), in 100 MiB files.
logDir: name: ''
  output file ${logDir}/access-${name}.log {
    roll_size 100MiB
    roll_keep_for 14d
  }
  format filter {
    wrap json
    fields {
      request>headers>Cf-Connecting-Ip delete
      request>headers>Cf-Connecting-Ipv6 delete
      request>headers>True-Client-Ip delete
      request>headers>X-Forwarded-For delete
      request>headers>X-Real-Ip delete
      request>headers>Forwarded delete
      request>headers>Cookie delete
      request>headers>Authorization delete
      resp_headers>Set-Cookie delete
    }
  }
''
