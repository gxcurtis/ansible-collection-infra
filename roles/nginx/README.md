# GXC.INFRA.NGINX

Install, configure, and manage the NGINX web server.

The role installs NGINX, manages virtual server configuration files, and enables and starts the service.

## Requirements

Red Hat OS family.

## Role Variables

### Virtual Servers

The `nginx_virtual_servers` dictionary defines virtual server configuration files under `/etc/nginx/conf.d/`.

Each dictionary key represents a configuration identifier and is used as the filename with a `.conf` extension. Each configuration file can contain multiple server blocks and location blocks.

Default:

```yaml
nginx_virtual_servers: {}
```

Example:

```yaml
nginx_virtual_servers:
  example:
    state: present
    servers:
      - listen:
          - 80
          - "[::]:80"
        server_name:
          - example.com
          - foo.example.com
        root: /srv/www
        index:
          - foo.html
          - index.html
        autoindex: false
        try_files:
          - $uri
          - $uri.html
          - $uri/
          - '=404'
        locations:
          - path: /files/
            autoindex: true
            autoindex_exact_size: false
            autoindex_localtime: true

          - path: /images/
            alias: /srv/images/
            try_files:
              - $uri
              - $uri.png
              - '=404'

          - path: /api/
            proxy_pass: http://localhost:8000

  internal:
    servers:
      - listen: 8080
        server_name: internal.example.com
        root: /srv/internal
        index: index.html

  legacy:
    state: absent
```

The preceding example creates the following configuration files:

```text
/etc/nginx/conf.d/
├── example.conf
└── internal.conf
```

The `legacy.conf` configuration file is removed if it exists.

### Configuration Options

| Option | Default | Description |
|--------|---------|-------------|
| `state` | `present` | Whether the configuration file should exist. Accepts `present` or `absent`. |
| `servers` | Undefined | List of server blocks. Required when state is `present`. |
| `locations` | Undefined | List of location blocks within a server. |
| `path` | Undefined | Location matching expression. Required within a location block. |

### Supported Directives

| Directive | Type | Server | Location |
|-----------|------|--------|----------|
| `listen` | Integer, string or list | Yes | No |
| `server_name` | String or list | Yes | No |
| `root` | String | Yes | Yes |
| `index` | String or list | Yes | Yes |
| `autoindex` | Boolean | Yes | Yes |
| `autoindex_exact_size` | Boolean | Yes | Yes |
| `autoindex_localtime` | Boolean | Yes | Yes |
| `try_files` | String or list | Yes | Yes |
| `alias` | String | No | Yes |
| `proxy_pass` | String | No | Yes |

Undefined directives are omitted from generated configuration files, preserving native NGINX defaults and inheritance behavior.

Refer to the [NGINX documentation](https://nginx.org/en/docs/) for directive syntax and behavior.

### Scalar and List Values

Applicable directives may be defined using either scalar or list values.

```yaml
listen: 80
server_name: example.com
index: index.html
```

Alternatively:

```yaml
listen:
  - 80
  - "[::]:80"
server_name:
  - example.com
  - www.example.com
index:
  - index.html
  - index.htm
```

Boolean values are converted to native NGINX `on` and `off` values.

### Notes

- The distribution-provided `nginx.conf` is retained.
- Existing unmanaged configuration files are not modified.
- Configuration identifiers should contain only letters, numbers, underscores, and hyphens.
- Document root and alias directories must already exist.
- Directives may be inherited or overridden within child contexts according to native NGINX behavior.
- The NGINX configuration is validated before the service is started or reloaded.

## Dependencies

None.

## Example Playbooks

### Basic Web Server

```yaml
---
- hosts: web
  become: true
  roles:
    - role: gxc.infra.nginx
      nginx_virtual_servers:
        website:
          servers:
            - listen: 80
              server_name: example.com
              root: /srv/www
              index: index.html
```

### File Repository

```yaml
---
- hosts: web
  become: true
  roles:
    - role: gxc.infra.nginx
      nginx_virtual_servers:
        repositories:
          servers:
            - listen: 80
              server_name: repos.example.com
              root: /srv/www/repos
              autoindex: true
              autoindex_exact_size: false
              autoindex_localtime: true
```

### Reverse Proxy

```yaml
---
- hosts: web
  become: true
  roles:
    - role: gxc.infra.nginx
      nginx_virtual_servers:
        proxy:
          servers:
            - listen: 80
              server_name: app.example.com
              locations:
                - path: /
                  proxy_pass: http://localhost:8000
```

## References

- [NGINX Documentation](https://nginx.org/en/docs/)
- [NGINX Directive Index](https://nginx.org/en/docs/dirindex.html)

## License

MIT

See [LICENSE](../../LICENSE) for details.

## Author Information

Copyright © 2026 Gino Curtis
