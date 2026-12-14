{{- define "kumi.hookAnnotations" -}}
helm.sh/hook: pre-install,pre-upgrade
helm.sh/hook-weight: {{ .weight | quote }}
helm.sh/hook-delete-policy: before-hook-creation
{{- end -}}

{{- define "kumi.hookJob" -}}
{{- $root := .root }}
{{- $job := .job }}
{{- $full := printf "%s-%s" (include "kumi.blockName" $root) .name | trunc 63 | trimSuffix "-" }}
{{- $env := include "kumi.envMap" (dict "root" $root "inherit" (ne (toString $job.inheritConfig) "false") "config" $job.config) | fromYaml }}
{{- $secret := $job.secretEnv | default dict }}
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ $full }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "kumi.componentLabels" (dict "root" $root "name" .name) | nindent 4 }}
  annotations:
    {{- include "kumi.hookAnnotations" (dict "weight" (sub .weight 5)) | nindent 4 }}
data:
  {{- include "kumi.stringData" $env | indent 2 }}
{{- if $secret }}
---
apiVersion: v1
kind: Secret
metadata:
  name: {{ $full }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "kumi.componentLabels" (dict "root" $root "name" .name) | nindent 4 }}
  annotations:
    {{- include "kumi.hookAnnotations" (dict "weight" (sub .weight 5)) | nindent 4 }}
type: Opaque
data:
  {{- include "kumi.b64Data" $secret | indent 2 }}
{{- end }}
---
apiVersion: batch/v1
kind: Job
metadata:
  name: {{ $full }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "kumi.componentLabels" (dict "root" $root "name" .name) | nindent 4 }}
  annotations:
    {{- include "kumi.hookAnnotations" (dict "weight" .weight) | nindent 4 }}
spec:
  backoffLimit: {{ $job.backoffLimit | default 3 }}
  activeDeadlineSeconds: {{ $job.activeDeadlineSeconds | default 600 }}
  template:
    metadata:
      labels:
        {{- include "kumi.componentLabels" (dict "root" $root "name" .name) | nindent 8 }}
      annotations:
        checksum/config: {{ toJson (dict "env" $env "secret" $secret) | sha256sum }}
    spec:
      restartPolicy: Never
      automountServiceAccountToken: false
      {{- with include "kumi.imagePullSecrets" $root | trim }}
      {{- . | nindent 6 }}
      {{- end }}
      securityContext:
        {{- mergeOverwrite (include "kumi.podSecurityContext" . | fromYaml) (deepCopy ($job.podSecurityContext | default dict)) | toYaml | nindent 8 }}
      {{- with $job.nodeSelector }}
      nodeSelector:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $job.tolerations }}
      tolerations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      containers:
        - name: {{ .name }}
          image: {{ include "kumi.image" (dict "root" $root "image" $job.image) }}
          imagePullPolicy: {{ include "kumi.imagePullPolicy" (dict "root" $root "image" $job.image) }}
          {{- with $job.command }}
          command:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $job.args }}
          args:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          env:
            - name: HOME
              value: /tmp
          envFrom:
            - configMapRef:
                name: {{ $full }}
            {{- if $secret }}
            - secretRef:
                name: {{ $full }}
            {{- end }}
            {{- with $job.existingSecret }}
            - secretRef:
                name: {{ . }}
            {{- end }}
          {{- with $job.resources }}
          resources:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          securityContext:
            {{- mergeOverwrite (include "kumi.containerSecurityContext" . | fromYaml) (deepCopy ($job.securityContext | default dict)) | toYaml | nindent 12 }}
          volumeMounts:
            - name: tmp
              mountPath: /tmp
      volumes:
        - name: tmp
          emptyDir:
            sizeLimit: 64Mi
{{- end -}}

{{- define "kumi.topicsJob" -}}
{{- $t := .Values.topics | default dict }}
{{- if and $t.enabled $t.names }}
{{- $brokers := $t.brokers | default (index (.Values.config | default dict) "KAFKA_BROKERS") | required "topics.brokers or config.KAFKA_BROKERS is required when topics.enabled" }}
{{- $args := list "topic" "create" "--if-not-exists" "-X" (printf "brokers=%s" $brokers) "-p" (toString ($t.partitions | default 3)) "-r" (toString ($t.replicas | default 1)) }}
{{- range $k, $v := $t.configs | default dict }}
{{- $args = concat $args (list "-c" (printf "%s=%s" $k (toString $v))) }}
{{- end }}
{{- $args = concat $args $t.names }}
{{- $job := dict "image" $t.image "command" (list "rpk") "args" $args "inheritConfig" false "resources" $t.resources "podSecurityContext" (dict "runAsUser" 101 "runAsGroup" 101 "fsGroup" 101) "backoffLimit" 6 }}
{{- include "kumi.hookJob" (dict "root" . "name" "topics" "job" $job "weight" -10) }}
{{- end }}
{{- end -}}

{{- define "kumi.migrationsJob" -}}
{{- $m := .Values.migrations | default dict }}
{{- if $m.enabled }}
{{- $job := mergeOverwrite (dict "args" (list "migrate" "up")) (deepCopy $m) }}
{{- include "kumi.hookJob" (dict "root" . "name" "migrate" "job" $job "weight" 0) }}
{{- end }}
{{- end -}}
