{{- define "kumi.defaultContainerPorts" -}}
{{- if eq (toString .runMode) "worker" -}}
- name: admin
  containerPort: 8081
{{- else -}}
- name: http
  containerPort: 8080
- name: admin
  containerPort: 8081
{{- end -}}
{{- end -}}

{{- define "kumi.defaultProbes" -}}
startup:
  httpGet: {path: /healthz, port: admin}
  periodSeconds: 2
  failureThreshold: 60
liveness:
  httpGet: {path: /healthz, port: admin}
  periodSeconds: 10
  timeoutSeconds: 3
  failureThreshold: 3
readiness:
  httpGet: {path: /readyz, port: admin}
  periodSeconds: 5
  timeoutSeconds: 3
  failureThreshold: 3
{{- end -}}

{{- define "kumi.podSecurityContext" -}}
runAsNonRoot: true
runAsUser: 65532
runAsGroup: 65532
fsGroup: 65532
seccompProfile:
  type: RuntimeDefault
{{- end -}}

{{- define "kumi.containerSecurityContext" -}}
allowPrivilegeEscalation: false
readOnlyRootFilesystem: true
capabilities:
  drop: [ALL]
{{- end -}}

{{- define "kumi.downwardEnv" -}}
- name: K8S_POD_NAME
  valueFrom: {fieldRef: {fieldPath: metadata.name}}
- name: K8S_NAMESPACE
  valueFrom: {fieldRef: {fieldPath: metadata.namespace}}
- name: K8S_NODE_NAME
  valueFrom: {fieldRef: {fieldPath: spec.nodeName}}
- name: OTEL_RESOURCE_ATTRIBUTES
  value: k8s.namespace.name=$(K8S_NAMESPACE),k8s.pod.name=$(K8S_POD_NAME),k8s.node.name=$(K8S_NODE_NAME)
{{- end -}}

{{- define "kumi.deployments" -}}
{{- range $name := include "kumi.componentNames" . | fromJsonArray }}
{{- $c := include "kumi.component" (dict "root" $ "name" $name) | fromYaml }}
{{- $full := include "kumi.componentFullname" (dict "root" $ "name" $name "component" $c) }}
{{- $ctx := include "kumi.componentContext" (dict "root" $ "component" $c) | fromYaml }}
{{- $probes := mergeOverwrite (include "kumi.defaultProbes" . | fromYaml) (deepCopy ($c.probes | default dict)) }}
{{- $autoscaling := $c.autoscaling | default dict }}
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ $full }}
  namespace: {{ $.Release.Namespace }}
  labels:
    {{- include "kumi.componentLabels" (dict "root" $ "name" $name) | nindent 4 }}
spec:
  {{- if not $autoscaling.enabled }}
  {{- /* Zero counts: it stops the component, which a restore needs (kumi-gitops, docs/restauracao.md). */}}
  replicas: {{ ternary 1 $c.replicas (kindIs "invalid" $c.replicas) }}
  {{- end }}
  revisionHistoryLimit: 3
  {{- with $c.strategy }}
  strategy:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  selector:
    matchLabels:
      {{- include "kumi.selectorLabels" (dict "root" $ "name" $name) | nindent 6 }}
  template:
    metadata:
      labels:
        {{- include "kumi.componentLabels" (dict "root" $ "name" $name) | nindent 8 }}
        {{- with $c.podLabels }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
      annotations:
        checksum/config: {{ toJson $ctx | sha256sum }}
        {{- with $c.podAnnotations }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
    spec:
      serviceAccountName: {{ include "kumi.serviceAccountName" $ }}
      automountServiceAccountToken: false
      {{- with include "kumi.imagePullSecrets" $ | trim }}
      {{- . | nindent 6 }}
      {{- end }}
      securityContext:
        {{- mergeOverwrite (include "kumi.podSecurityContext" . | fromYaml) (deepCopy ($c.podSecurityContext | default dict)) | toYaml | nindent 8 }}
      terminationGracePeriodSeconds: {{ $c.terminationGracePeriodSeconds | default 30 }}
      {{- with $c.priorityClassName }}
      priorityClassName: {{ . }}
      {{- end }}
      {{- with $c.nodeSelector }}
      nodeSelector:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $c.affinity }}
      affinity:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $c.tolerations }}
      tolerations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $c.topologySpreadConstraints }}
      topologySpreadConstraints:
        {{- range . }}
        {{- $tsc := deepCopy . }}
        {{- if not $tsc.labelSelector }}
        {{- $_ := set $tsc "labelSelector" (dict "matchLabels" (include "kumi.selectorLabels" (dict "root" $ "name" $name) | fromYaml)) }}
        {{- end }}
        - {{- toYaml $tsc | nindent 10 }}
        {{- end }}
      {{- end }}
      containers:
        - name: {{ $name }}
          image: {{ include "kumi.image" (dict "root" $ "image" $c.image) }}
          imagePullPolicy: {{ include "kumi.imagePullPolicy" (dict "root" $ "image" $c.image) }}
          {{- with $c.command }}
          command:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $c.args }}
          args:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          ports:
            {{- if $c.ports }}
            {{- toYaml $c.ports | nindent 12 }}
            {{- else }}
            {{- include "kumi.defaultContainerPorts" $c | nindent 12 }}
            {{- end }}
          env:
            {{- include "kumi.downwardEnv" . | nindent 12 }}
            {{- include "kumi.mountedEnv" $ | nindent 12 }}
            {{- $urls := mergeOverwrite (deepCopy (($.Values.database | default dict).urls | default dict)) (deepCopy (($c.database | default dict).urls | default dict)) }}
            {{- include "kumi.databaseEnv" (dict "root" $ "urls" $urls) | nindent 12 }}
            {{- with $c.env }}
            {{- toYaml . | nindent 12 }}
            {{- end }}
          envFrom:
            - configMapRef:
                name: {{ $full }}
            {{- if $ctx.secret }}
            - secretRef:
                name: {{ $full }}
            {{- end }}
            {{- if ne (toString $c.inheritConfig) "false" }}
            {{- with $.Values.existingSecret }}
            - secretRef:
                name: {{ . }}
            {{- end }}
            {{- end }}
            {{- with $c.existingSecret }}
            - secretRef:
                name: {{ . }}
            {{- end }}
            {{- if ne (toString $c.inheritConfig) "false" }}
            {{- range $.Values.envFromSecrets }}
            - secretRef:
                name: {{ . }}
            {{- end }}
            {{- end }}
          {{- with $probes.startup }}
          startupProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $probes.liveness }}
          livenessProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $probes.readiness }}
          readinessProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $c.resources }}
          resources:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          securityContext:
            {{- mergeOverwrite (include "kumi.containerSecurityContext" . | fromYaml) (deepCopy ($c.securityContext | default dict)) | toYaml | nindent 12 }}
          volumeMounts:
            - name: tmp
              mountPath: /tmp
            {{- if $ctx.files }}
            - name: files
              mountPath: {{ $c.filesMountPath | default "/config" }}
              readOnly: true
            {{- end }}
            {{- include "kumi.mountedVolumeMounts" $ | nindent 12 }}
            {{- include "kumi.databaseVolumeMount" (dict "root" $ "urls" $urls) | nindent 12 }}
            {{- with $c.extraVolumeMounts }}
            {{- toYaml . | nindent 12 }}
            {{- end }}
      volumes:
        - name: tmp
          emptyDir:
            sizeLimit: {{ $c.tmpSizeLimit | default "64Mi" }}
        {{- if $ctx.files }}
        - name: files
          configMap:
            name: {{ $full }}-files
        {{- end }}
        {{- include "kumi.mountedVolumes" $ | nindent 8 }}
        {{- include "kumi.databaseVolume" (dict "root" $ "urls" $urls) | nindent 8 }}
        {{- with $c.extraVolumes }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
{{- end }}
{{- end -}}
