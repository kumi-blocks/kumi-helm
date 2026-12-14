{{- define "kumi.serviceAccount" -}}
{{- if .Values.serviceAccount.create }}
apiVersion: v1
kind: ServiceAccount
metadata:
  name: {{ include "kumi.serviceAccountName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "kumi.labels" . | nindent 4 }}
  {{- with .Values.serviceAccount.annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
automountServiceAccountToken: false
{{- end }}
{{- end -}}

{{- define "kumi.configs" -}}
{{- range $name := include "kumi.componentNames" . | fromJsonArray }}
{{- $c := include "kumi.component" (dict "root" $ "name" $name) | fromYaml }}
{{- $full := include "kumi.componentFullname" (dict "root" $ "name" $name "component" $c) }}
{{- $ctx := include "kumi.componentContext" (dict "root" $ "component" $c) | fromYaml }}
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ $full }}
  namespace: {{ $.Release.Namespace }}
  labels:
    {{- include "kumi.componentLabels" (dict "root" $ "name" $name) | nindent 4 }}
data:
  {{- include "kumi.stringData" $ctx.env | indent 2 }}
{{- if $ctx.secret }}
---
apiVersion: v1
kind: Secret
metadata:
  name: {{ $full }}
  namespace: {{ $.Release.Namespace }}
  labels:
    {{- include "kumi.componentLabels" (dict "root" $ "name" $name) | nindent 4 }}
type: Opaque
data:
  {{- include "kumi.b64Data" $ctx.secret | indent 2 }}
{{- end }}
{{- if $ctx.files }}
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ $full }}-files
  namespace: {{ $.Release.Namespace }}
  labels:
    {{- include "kumi.componentLabels" (dict "root" $ "name" $name) | nindent 4 }}
data:
  {{- range $file, $content := $ctx.files }}
  {{ $file }}: |
    {{- $content | nindent 4 }}
  {{- end }}
{{- end }}
{{- end }}
{{- end -}}

{{- define "kumi.services" -}}
{{- range $name := include "kumi.componentNames" . | fromJsonArray }}
{{- $c := include "kumi.component" (dict "root" $ "name" $name) | fromYaml }}
{{- $full := include "kumi.componentFullname" (dict "root" $ "name" $name "component" $c) }}
{{- $svc := $c.service | default dict }}
{{- $enabled := ternary (ne (toString $svc.enabled) "false") (eq (toString $svc.enabled) "true") (ne (toString $c.runMode) "worker") }}
{{- if $enabled }}
---
apiVersion: v1
kind: Service
metadata:
  name: {{ $full }}
  namespace: {{ $.Release.Namespace }}
  labels:
    {{- include "kumi.componentLabels" (dict "root" $ "name" $name) | nindent 4 }}
  {{- with $svc.annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
spec:
  type: {{ $svc.type | default "ClusterIP" }}
  selector:
    {{- include "kumi.selectorLabels" (dict "root" $ "name" $name) | nindent 4 }}
  ports:
    {{- range ($svc.ports | default (list (dict "name" "http" "port" 8080 "targetPort" "http"))) }}
    - name: {{ .name }}
      port: {{ .port }}
      targetPort: {{ .targetPort | default .name }}
      protocol: {{ .protocol | default "TCP" }}
      {{- with .appProtocol }}
      appProtocol: {{ . }}
      {{- end }}
    {{- end }}
{{- end }}
{{- $expose := $c.expose | default dict }}
{{- if $expose.enabled }}
---
apiVersion: v1
kind: Service
metadata:
  name: {{ $full }}-external
  namespace: {{ $.Release.Namespace }}
  labels:
    {{- include "kumi.componentLabels" (dict "root" $ "name" $name) | nindent 4 }}
  {{- with $expose.annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
spec:
  type: {{ $expose.type | default "LoadBalancer" }}
  {{- with $expose.externalTrafficPolicy }}
  externalTrafficPolicy: {{ . }}
  {{- end }}
  {{- with $expose.loadBalancerSourceRanges }}
  loadBalancerSourceRanges:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  selector:
    {{- include "kumi.selectorLabels" (dict "root" $ "name" $name) | nindent 4 }}
  ports:
    {{- range $expose.ports }}
    - name: {{ .name }}
      port: {{ .port }}
      targetPort: {{ .targetPort | default .name }}
      protocol: TCP
      {{- with .nodePort }}
      nodePort: {{ . }}
      {{- end }}
    {{- end }}
{{- end }}
{{- end }}
{{- end -}}

{{- define "kumi.autoscaling" -}}
{{- range $name := include "kumi.componentNames" . | fromJsonArray }}
{{- $c := include "kumi.component" (dict "root" $ "name" $name) | fromYaml }}
{{- $full := include "kumi.componentFullname" (dict "root" $ "name" $name "component" $c) }}
{{- $hpa := $c.autoscaling | default dict }}
{{- if $hpa.enabled }}
---
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: {{ $full }}
  namespace: {{ $.Release.Namespace }}
  labels:
    {{- include "kumi.componentLabels" (dict "root" $ "name" $name) | nindent 4 }}
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: {{ $full }}
  minReplicas: {{ $hpa.minReplicas | default 2 }}
  maxReplicas: {{ $hpa.maxReplicas | default 6 }}
  metrics:
    - type: Resource
      resource:
        name: cpu
        target:
          type: Utilization
          averageUtilization: {{ $hpa.targetCPUUtilizationPercentage | default 70 }}
    {{- with $hpa.targetMemoryUtilizationPercentage }}
    - type: Resource
      resource:
        name: memory
        target:
          type: Utilization
          averageUtilization: {{ . }}
    {{- end }}
{{- end }}
{{- $pdb := $c.pdb | default dict }}
{{- if $pdb.enabled }}
---
apiVersion: policy/v1
kind: PodDisruptionBudget
metadata:
  name: {{ $full }}
  namespace: {{ $.Release.Namespace }}
  labels:
    {{- include "kumi.componentLabels" (dict "root" $ "name" $name) | nindent 4 }}
spec:
  {{- if hasKey $pdb "maxUnavailable" }}
  maxUnavailable: {{ $pdb.maxUnavailable }}
  {{- else }}
  minAvailable: {{ $pdb.minAvailable | default 1 }}
  {{- end }}
  selector:
    matchLabels:
      {{- include "kumi.selectorLabels" (dict "root" $ "name" $name) | nindent 6 }}
{{- end }}
{{- end }}
{{- end -}}

{{- define "kumi.networkPolicies" -}}
{{- $np := .Values.networkPolicy | default dict }}
{{- if $np.enabled }}
{{- range $name := include "kumi.componentNames" $ | fromJsonArray }}
{{- $c := include "kumi.component" (dict "root" $ "name" $name) | fromYaml }}
{{- $full := include "kumi.componentFullname" (dict "root" $ "name" $name "component" $c) }}
{{- $cnp := $c.networkPolicy | default dict }}
{{- $expose := $c.expose | default dict }}
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: {{ $full }}
  namespace: {{ $.Release.Namespace }}
  labels:
    {{- include "kumi.componentLabels" (dict "root" $ "name" $name) | nindent 4 }}
spec:
  podSelector:
    matchLabels:
      {{- include "kumi.selectorLabels" (dict "root" $ "name" $name) | nindent 6 }}
  policyTypes: [Ingress]
  ingress:
    {{- if $cnp.allowAll }}
    - {}
    {{- else }}
    - from:
        - podSelector:
            matchLabels:
              app.kubernetes.io/instance: {{ $.Release.Name }}
        {{- with $np.from }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
        {{- with $cnp.from }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
    {{- with $np.probeCIDRs }}
    - from:
        {{- range . }}
        - ipBlock:
            cidr: {{ . }}
        {{- end }}
      ports:
        - port: admin
    {{- end }}
    {{- if $expose.enabled }}
    - ports:
        {{- range $expose.ports }}
        - port: {{ .targetPort | default .name }}
        {{- end }}
    {{- end }}
    {{- end }}
{{- end }}
{{- end }}
{{- end -}}
