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
