{{- define "kumi-postgres.cluster" -}}
{{- default .Release.Name .Values.clusterName | trunc 50 | trimSuffix "-" -}}
{{- end -}}

{{- define "kumi-postgres.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: kumi
{{- end -}}

{{- define "kumi-postgres.roleSecretName" -}}
{{- if .role.existingSecret -}}
{{- .role.existingSecret -}}
{{- else -}}
{{- printf "%s-%s" (include "kumi-postgres.cluster" .root) (.role.name | replace "_" "-") -}}
{{- end -}}
{{- end -}}

{{- define "kumi-postgres.roleSecret" -}}
{{- if not .role.existingSecret }}
{{- $name := include "kumi-postgres.roleSecretName" . }}
{{- $password := .role.password }}
{{- if not $password }}
{{- $data := (lookup "v1" "Secret" .root.Release.Namespace $name).data | default dict }}
{{- $password = (index $data "password" | default "" | b64dec) | default (randAlphaNum 32) }}
{{- end }}
---
apiVersion: v1
kind: Secret
metadata:
  name: {{ $name }}
  namespace: {{ .root.Release.Namespace }}
  labels:
    {{- include "kumi-postgres.labels" .root | nindent 4 }}
    cnpg.io/reload: "true"
type: kubernetes.io/basic-auth
data:
  username: {{ .role.name | b64enc | quote }}
  password: {{ $password | b64enc | quote }}
{{- end }}
{{- end -}}
