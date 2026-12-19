{{- define "kumi.databaseEnv" -}}
{{- $db := .root.Values.database | default dict -}}
{{- $urls := .urls | default dict -}}
{{- if $urls -}}
{{- $roles := dict -}}
{{- range $name, $spec := $urls -}}
{{- $s := ternary (dict "role" $spec) $spec (kindIs "string" $spec) -}}
{{- $_ := set $roles $s.role (index ($db.roles | default dict) $s.role | required (printf "database.roles.%s is required by %s" $s.role $name)) -}}
{{- end -}}
{{- range $role, $user := $roles }}
- name: KUMI_DB_PASSWORD_{{ upper $role }}
  valueFrom:
    secretKeyRef:
      name: {{ $db.passwordSecret | required "database.passwordSecret is required" }}
      key: {{ $user }}
{{- end }}
{{- range $name, $spec := $urls }}
{{- $s := ternary (dict "role" $spec) $spec (kindIs "string" $spec) }}
{{- $user := index $db.roles $s.role }}
{{- $pw := printf "$(KUMI_DB_PASSWORD_%s)" (upper $s.role) }}
{{- $host := $db.host | required "database.host is required" }}
{{- $port := toString ($db.port | default 5432) }}
{{- $sslmode := $db.sslmode | default "require" }}
{{- $params := $s.params | default dict }}
- name: {{ $name }}
  {{- if eq (toString $s.format) "dsn" }}
  {{- $extra := list }}
  {{- range $k, $v := $params }}{{ $extra = append $extra (printf "%s=%s" $k (toString $v)) }}{{ end }}
  value: {{ printf "user=%s password=%s host=%s port=%s sslmode=%s dbname=%s %s" $user $pw $host $port $sslmode $db.name (join " " $extra) | trim | quote }}
  {{- else }}
  {{- $query := list (printf "sslmode=%s" $sslmode) }}
  {{- range $k, $v := $params }}{{ $query = append $query (printf "%s=%s" $k (toString $v)) }}{{ end }}
  value: {{ printf "postgres://%s:%s@%s:%s/%s?%s" $user $pw $host $port $db.name (join "&" $query) | quote }}
  {{- end }}
{{- end }}
{{- end -}}
{{- end -}}

{{- define "kumi.mountedEnv" -}}
{{- $keys := .Values.keys | default dict -}}
{{- $license := .Values.license | default dict -}}
{{- $tenancy := .Values.tenancy | default dict -}}
{{- with $keys.provider }}
- name: KEYS_PROVIDER
  value: {{ . | quote }}
{{- if eq . "local" }}
- name: KEYS_LOCAL_DIR
  value: {{ $keys.dir | default "/etc/kumi/keys" | quote }}
{{- end }}
{{- end }}
{{- if $license.enabled }}
- name: LICENSE_FILE
  value: /etc/kumi/license/license.jwt
{{- with $license.deploymentId }}
- name: LICENSE_DEPLOYMENT_ID
  value: {{ . | quote }}
{{- end }}
{{- if $license.devTrustedKeys }}
- name: LICENSE_DEV_TRUSTED_KEYS_FILE
  value: /etc/kumi/license/trusted_keys.json
{{- end }}
{{- end }}
{{- with $tenancy.feed }}
- name: TENANCY_FEED
  value: {{ . | quote }}
{{- if eq . "file" }}
- name: TENANCY_FEED_FILE
  value: /etc/kumi/tenancy/tenants.json
{{- end }}
{{- end }}
{{- end -}}

{{- define "kumi.mountedVolumes" -}}
{{- $keys := .Values.keys | default dict -}}
{{- $license := .Values.license | default dict -}}
{{- $tenancy := .Values.tenancy | default dict -}}
{{- if eq (toString $keys.provider) "local" }}
- name: keys
  secret:
    secretName: {{ $keys.secret | required "keys.secret is required with keys.provider local" }}
    defaultMode: 0440
    items:
      {{- range $keys.rings }}
      - {key: {{ printf "%s.pem" . }}, path: {{ printf "%s/v1.pem" . }}}
      {{- end }}
      {{- range $keys.ciphers }}
      - {key: {{ . }}, path: {{ printf "%s/v1" . }}}
      {{- end }}
{{- end }}
{{- if $license.enabled }}
- name: license
  secret:
    secretName: {{ $license.secret | default "kumi-license" }}
    items:
      - {key: license.jwt, path: license.jwt}
      {{- if $license.devTrustedKeys }}
      - {key: trusted_keys.json, path: trusted_keys.json}
      {{- end }}
{{- end }}
{{- if eq (toString $tenancy.feed) "file" }}
- name: tenancy
  secret:
    secretName: {{ $tenancy.secret | default "kumi-license" }}
    items:
      - {key: tenants.json, path: tenants.json}
{{- end }}
{{- end -}}

{{- define "kumi.mountedVolumeMounts" -}}
{{- $keys := .Values.keys | default dict -}}
{{- $license := .Values.license | default dict -}}
{{- $tenancy := .Values.tenancy | default dict -}}
{{- if eq (toString $keys.provider) "local" }}
- name: keys
  mountPath: {{ $keys.dir | default "/etc/kumi/keys" }}
  readOnly: true
{{- end }}
{{- if $license.enabled }}
- name: license
  mountPath: /etc/kumi/license
  readOnly: true
{{- end }}
{{- if eq (toString $tenancy.feed) "file" }}
- name: tenancy
  mountPath: /etc/kumi/tenancy
  readOnly: true
{{- end }}
{{- end -}}

{{- define "kumi.httpRoutes" -}}
{{- $r := .Values.route | default dict }}
{{- if $r.enabled }}
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: {{ include "kumi.blockName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "kumi.labels" . | nindent 4 }}
spec:
  parentRefs:
    {{- toYaml ($r.parentRefs | required "route.parentRefs is required when route.enabled") | nindent 4 }}
  {{- with $r.hostnames }}
  hostnames:
    {{- range . }}
    - {{ tpl . $ | quote }}
    {{- end }}
  {{- end }}
  rules:
    {{- range $r.rules }}
    {{- $c := include "kumi.component" (dict "root" $ "name" .component) | fromYaml }}
    - matches:
        - path:
            type: PathPrefix
            value: {{ .path | default "/" }}
          {{- with .method }}
          method: {{ . }}
          {{- end }}
      backendRefs:
        - name: {{ include "kumi.componentFullname" (dict "root" $ "name" .component "component" $c) }}
          port: {{ .port | default 8080 }}
    {{- end }}
{{- end }}
{{- end -}}

{{- define "kumi.all" -}}
{{ include "kumi.serviceAccount" . }}
{{ include "kumi.configs" . }}
{{ include "kumi.deployments" . }}
{{ include "kumi.services" . }}
{{ include "kumi.autoscaling" . }}
{{ include "kumi.networkPolicies" . }}
{{ include "kumi.migrationsJob" . }}
{{ include "kumi.httpRoutes" . }}
{{- end -}}
