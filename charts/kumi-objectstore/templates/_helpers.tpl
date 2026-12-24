{{- define "kumi-objectstore.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
{{ include "kumi-objectstore.selector" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: kumi
{{- end -}}

{{- define "kumi-objectstore.selector" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "kumi-objectstore.securityContext" -}}
allowPrivilegeEscalation: false
readOnlyRootFilesystem: true
capabilities: {drop: [ALL]}
{{- end -}}

{{- define "kumi-objectstore.actions" -}}
{{- $actions := list -}}
{{- $grants := list "Read" "Write" "List" "Tagging" -}}
{{- if ne (toString .admin) "false" -}}{{- $grants = append $grants "Admin" -}}{{- end -}}
{{- range .buckets -}}
{{- $b := . -}}
{{- range $grants -}}
{{- $actions = append $actions (printf "%q" (printf "%s:%s" . $b)) -}}
{{- end -}}
{{- end -}}
{{- join "," $actions -}}
{{- end -}}
