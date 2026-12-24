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
      # Never keeps the failed pods and their logs: with OnFailure the Job deletes its pod when it gives up.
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
      {{- $urls := ($job.database | default dict).urls }}
      {{- if $urls }}
      # The network policy opens to a pod a moment after it starts (ADR 46), so a first connection can be refused.
      initContainers:
        - name: wait-for-postgres
          image: {{ $job.waitImage | default "postgres:18-alpine" }}
          command: [sh, -c]
          args:
            - |
              for _ in $(seq 60); do pg_isready -q -t 2 && exit 0; sleep 1; done
              echo "$PGHOST:$PGPORT did not answer" >&2; exit 1
          env:
            - {name: PGHOST, value: {{ $root.Values.database.host | quote }}}
            - {name: PGPORT, value: {{ $root.Values.database.port | quote }}}
            # pg_isready signs in as nobody, but it wants a name, and the user of the pod has none.
            - {name: PGUSER, value: wait}
          resources:
            {{- toYaml ($job.resources | default dict) | nindent 12 }}
          securityContext:
            {{- include "kumi.containerSecurityContext" . | nindent 12 }}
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
            {{- if $job.mounts }}
            {{- include "kumi.mountedEnv" $root | nindent 12 }}
            {{- end }}
            {{- include "kumi.databaseEnv" (dict "root" $root "urls" $urls) | nindent 12 }}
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
            {{- if $job.mounts }}
            {{- include "kumi.mountedVolumeMounts" $root | nindent 12 }}
            {{- end }}
            {{- include "kumi.databaseVolumeMount" (dict "root" $root "urls" $urls) | nindent 12 }}
      volumes:
        - name: tmp
          emptyDir:
            sizeLimit: 64Mi
        {{- if $job.mounts }}
        {{- include "kumi.mountedVolumes" $root | nindent 8 }}
        {{- end }}
        {{- include "kumi.databaseVolume" (dict "root" $root "urls" $urls) | nindent 8 }}
{{- end -}}

{{- define "kumi.migrationsJob" -}}
{{- $m := .Values.migrations | default dict }}
{{- if $m.enabled }}
{{- $job := mergeOverwrite (dict "args" (list "migrate" "up") "mounts" true) (deepCopy $m) }}
{{- include "kumi.hookJob" (dict "root" . "name" "migrate" "job" $job "weight" 0) }}
{{- end }}
{{- end -}}
