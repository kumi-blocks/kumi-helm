{{- define "kumi.databaseUsers" -}}
{{- $db := .root.Values.database | default dict -}}
{{- $users := dict -}}
{{- range $name, $spec := (.urls | default dict) -}}
{{- $s := ternary (dict "role" $spec) $spec (kindIs "string" $spec) -}}
{{- $_ := set $users (index ($db.roles | default dict) $s.role | required (printf "database.roles.%s is required by %s" $s.role $name)) true -}}
{{- end -}}
{{- keys $users | sortAlpha | toJson -}}
{{- end -}}

{{/* The URLs carry no password: kumi-store reads it from KUMI_DB_PASSWORD_DIR/<user>, a file of passwordSecret. */}}
{{- define "kumi.databaseEnv" -}}
{{- $db := .root.Values.database | default dict -}}
{{- $urls := .urls | default dict -}}
{{- if $urls -}}
- name: KUMI_DB_PASSWORD_DIR
  value: /etc/kumi/db
{{- range $name, $spec := $urls }}
{{- $s := ternary (dict "role" $spec) $spec (kindIs "string" $spec) }}
{{- $user := index $db.roles $s.role }}
{{- $host := $db.host | required "database.host is required" }}
{{- $port := toString ($db.port | default 5432) }}
{{- /* The server proves its name against a CA, or the connection fails (ADR 47). */}}
{{- $params := merge (dict "sslmode" "verify-full") ($s.params | default dict) }}
{{- if ($db.ca | default dict).configMap }}{{ $_ := set $params "sslrootcert" "/etc/kumi/ca/ca.crt" }}{{ end }}
- name: {{ $name }}
  {{- if eq (toString $s.format) "dsn" }}
  {{- $extra := list }}
  {{- range $k, $v := $params }}{{ $extra = append $extra (printf "%s=%s" $k (toString $v)) }}{{ end }}
  value: {{ printf "user=%s host=%s port=%s dbname=%s %s" $user $host $port $db.name (join " " $extra) | trim | quote }}
  {{- else }}
  {{- $query := list }}
  {{- range $k, $v := $params }}{{ $query = append $query (printf "%s=%s" $k (toString $v)) }}{{ end }}
  value: {{ printf "postgres://%s@%s:%s/%s?%s" $user $host $port $db.name (join "&" $query) | quote }}
  {{- end }}
{{- end }}
{{- end -}}
{{- end -}}

{{- define "kumi.databaseVolume" -}}
{{- $users := include "kumi.databaseUsers" . | fromJsonArray -}}
{{- if $users }}
- name: db
  secret:
    secretName: {{ (.root.Values.database | default dict).passwordSecret | required "database.passwordSecret is required" }}
    defaultMode: 0440
    items:
      {{- range $users }}
      - {key: {{ . }}, path: {{ . }}}
      {{- end }}
{{- with (.root.Values.database.ca | default dict) }}
{{- if .configMap }}
- name: db-ca
  configMap:
    name: {{ .configMap }}
    items:
      - {key: {{ .key | default "ca.crt" }}, path: ca.crt}
{{- end }}
{{- end }}
{{- end }}
{{- end -}}

{{- define "kumi.databaseVolumeMount" -}}
{{- if .urls }}
- name: db
  mountPath: /etc/kumi/db
  readOnly: true
{{- if ((.root.Values.database | default dict).ca | default dict).configMap }}
- name: db-ca
  mountPath: /etc/kumi/ca
  readOnly: true
{{- end }}
{{- end }}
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
  value: /etc/kumi/license/tenants.json
{{- end }}
{{- end }}
{{- end -}}

{{/* license.jwt and tenants.json are a pair (ADR 39), so they share one volume with no subPath: the kubelet swaps both at once. */}}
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
{{- $tenantsFile := eq (toString $tenancy.feed) "file" }}
{{- if or $license.enabled $tenantsFile }}
- name: license
  secret:
    secretName: {{ $license.secret | default "kumi-license" }}
    items:
      {{- if $license.enabled }}
      - {key: license.jwt, path: license.jwt}
      {{- if $license.devTrustedKeys }}
      - {key: trusted_keys.json, path: trusted_keys.json}
      {{- end }}
      {{- end }}
      {{- if $tenantsFile }}
      - {key: tenants.json, path: tenants.json}
      {{- end }}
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
{{- if or $license.enabled (eq (toString $tenancy.feed) "file") }}
- name: license
  mountPath: /etc/kumi/license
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
    {{- tpl (toYaml ($r.parentRefs | required "route.parentRefs is required when route.enabled")) $ | nindent 4 }}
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
      {{- with ($.Values.global | default dict).hstsMaxAge }}
      filters:
        - type: ResponseHeaderModifier
          responseHeaderModifier:
            set: [{name: Strict-Transport-Security, value: max-age={{ . | int }}}]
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
{{ include "kumi.migrationsJob" . }}
{{ include "kumi.httpRoutes" . }}
{{- end -}}
