# edge proxy tests

The integration spec at `spec/integration/edge_proxy_spec.rb` starts an
edge proxy in front of a Capybara Rails server. This exercises edge
behavior (the `config/nginx.sample.conf` contract) against the real
application without treating proxy configuration as a browser interaction.

The same specs run against either edge implementation:

- `nginx` (default) via `spec/support/edge_test_proxy.rb`'s Nginx adapter,
  which runs the real sample config.
- `hedgehog` (Rust/Pingora, external repo) via its adapter, which starts
  the binary with the documented environment config.

## Running

```sh
# nginx (requires nginx on $PATH; spec skips when absent)
bin/rspec spec/integration/edge_proxy_spec.rb

# hedgehog
EDGE=hedgehog HEDGEHOG_BIN=/path/to/hedgehog \
  bin/rspec spec/integration/edge_proxy_spec.rb
```

Set `NGINX_BIN` to test a specific nginx executable.

## How it works

Adapters share a small surface (`start/stop/url/get/access_log/
dynamic_marker_header`) and specs never branch on the implementation. The
nginx adapter rewrites deployment-specific ports and filesystem paths into
a temporary directory, runs the real sample config as a subprocess, and
installs a temporary outlet inside `location @discourse`; the hedgehog
adapter drives the equivalent Rails-fallback assertion off the app's own
`X-Discourse-Route` header. Brotli directives are disabled for nginx
because that optional module is not available in every development build.
