# Внешний URL, по которому GitLab доступен через nginx
external_url 'https://gitlab.example.local'

# --- OmniAuth OpenID Connect (Keycloak) ---
gitlab_rails['omniauth_enabled'] = true
gitlab_rails['omniauth_allow_single_sign_on'] = ['openid_connect']
gitlab_rails['omniauth_block_auto_created_users'] = false
gitlab_rails['omniauth_providers'] = [
  {
    name: 'openid_connect',
    label: 'Keycloak',
    args: {
      name: 'openid_connect',
      scope: ['openid', 'profile', 'email'],
      response_type: 'code',
      issuer: 'https://keycloak.example.local/realms/team',
      discovery: true,
      client_auth_method: 'query',
      uid_field: 'preferred_username',
      send_scope_to_token_endpoint: 'false',
      pkce: true,
      client_options: {
        identifier: 'gitlab',
        secret: 'change_me_gitlab_secret',
        redirect_uri: 'https://gitlab.example.local/users/auth/openid_connect/callback'
      }
    }
  }
]

# --- Доверие к IP от внешнего nginx (для корректной работы rate limits и логов) ---
nginx['real_ip_trusted_addresses'] = ['192.168.1.0/24'] # замени на IP/сеть nginx
nginx['real_ip_header'] = 'X-Forwarded-For'
nginx['real_ip_recursive'] = 'on'

# --- Prometheus-метрики для мониторинга (Часть 4) ---
prometheus['listen_address'] = '0.0.0.0:9090'
# Метрики GitLab доступны на /-/metrics и /-/sidekiq/metrics

# --- Container Registry (если используешь) ---
registry_external_url 'https://registry.example.local'
registry['enable'] = true
gitlab_rails['registry_enabled'] = true
registry['registry_http_addr'] = '0.0.0.0:5000'
registry_nginx['enable'] = false # проксированием занимается внешний nginx