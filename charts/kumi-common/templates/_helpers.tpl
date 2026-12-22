{{- define "kumi.blockName" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "kumi.componentNames" -}}
{{- $names := list -}}
{{- range $name := keys (.Values.components | default dict) | sortAlpha -}}
{{- $c := include "kumi.component" (dict "root" $ "name" $name) | fromYaml -}}
{{- if ne (toString $c.enabled) "false" -}}
{{- $names = append $names $name -}}
{{- end -}}
{{- end -}}
{{- toJson $names -}}
{{- end -}}

{{- define "kumi.component" -}}
{{- $defaults := deepCopy (.root.Values.componentDefaults | default dict) -}}
{{- $own := deepCopy (index (.root.Values.components | default dict) .name | default dict) -}}
{{- toYaml (mergeOverwrite $defaults $own) -}}
{{- end -}}

{{- define "kumi.componentFullname" -}}
{{- if .component.fullnameOverride -}}
{{- .component.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" (include "kumi.blockName" .root) .name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{- define "kumi.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
app.kubernetes.io/name: {{ include "kumi.blockName" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: kumi
{{- end -}}

{{- define "kumi.selectorLabels" -}}
app.kubernetes.io/name: {{ include "kumi.blockName" .root }}
app.kubernetes.io/instance: {{ .root.Release.Name }}
app.kubernetes.io/component: {{ .name }}
{{- end -}}

{{- define "kumi.componentLabels" -}}
{{ include "kumi.labels" .root }}
app.kubernetes.io/component: {{ .name }}
{{- end -}}

{{- define "kumi.serviceAccountName" -}}
{{- if .Values.serviceAccount.create -}}
{{- default (include "kumi.blockName" .) .Values.serviceAccount.name -}}
{{- else -}}
{{- default "default" .Values.serviceAccount.name -}}
{{- end -}}
{{- end -}}

{{- define "kumi.image" -}}
{{- $global := .root.Values.global | default dict -}}
{{- $img := mergeOverwrite (deepCopy (.root.Values.image | default dict)) (deepCopy (.image | default dict)) -}}
{{- $registry := $img.registry | default $global.imageRegistry -}}
{{- $tag := $img.tag | default $global.imageTag | default .root.Chart.AppVersion -}}
{{- if $img.digest -}}
{{- $tag = printf "%s@%s" $tag $img.digest -}}
{{- end -}}
{{- if $registry -}}
{{- printf "%s/%s:%s" $registry $img.repository $tag -}}
{{- else -}}
{{- printf "%s:%s" $img.repository $tag -}}
{{- end -}}
{{- end -}}

{{- define "kumi.imagePullPolicy" -}}
{{- $img := mergeOverwrite (deepCopy (.root.Values.image | default dict)) (deepCopy (.image | default dict)) -}}
{{- $img.pullPolicy | default "IfNotPresent" -}}
{{- end -}}

{{- define "kumi.imagePullSecrets" -}}
{{- $global := .Values.global | default dict -}}
{{- $secrets := concat ($global.imagePullSecrets | default list) (.Values.imagePullSecrets | default list) | uniq -}}
{{- if $secrets }}
imagePullSecrets:
{{- range $secrets }}
  - name: {{ . }}
{{- end }}
{{- end -}}
{{- end -}}

{{- define "kumi.envMap" -}}
{{- $global := .root.Values.global | default dict -}}
{{- $env := dict -}}
{{- with $global.environment -}}
{{- $_ := set $env "DEPLOYMENT_ENV" . -}}
{{- end -}}
{{- with $global.installation -}}
{{- $_ := set $env "KUMI_INSTALLATION" . -}}
{{- end -}}
{{- with $global.trustedProxies -}}
{{- $_ := set $env "AUTH_TRUSTED_PROXIES" . -}}
{{- end -}}
{{- with ($global.otel | default dict).endpoint -}}
{{- $_ := set $env "OTEL_EXPORTER_OTLP_ENDPOINT" . -}}
{{- end -}}
{{- if .inherit -}}
{{- $env = mergeOverwrite $env (deepCopy (.root.Values.config | default dict)) -}}
{{- end -}}
{{- with .runMode -}}
{{- $_ := set $env "RUN_MODE" . -}}
{{- end -}}
{{- $env = mergeOverwrite $env (deepCopy (.config | default dict)) -}}
{{- range $k, $v := $env -}}
{{- $_ := set $env $k (tpl (toString $v) $.root) -}}
{{- end -}}
{{- toYaml $env -}}
{{- end -}}

{{- define "kumi.secretMap" -}}
{{- $env := dict -}}
{{- if .inherit -}}
{{- $env = deepCopy (.root.Values.secretEnv | default dict) -}}
{{- end -}}
{{- $env = mergeOverwrite $env (deepCopy (.secretEnv | default dict)) -}}
{{- toYaml $env -}}
{{- end -}}

{{- define "kumi.stringData" -}}
{{- range $k, $v := . }}
{{ $k }}: {{ $v | toString | quote }}
{{- end -}}
{{- end -}}

{{- define "kumi.b64Data" -}}
{{- range $k, $v := . }}
{{ $k }}: {{ $v | toString | b64enc | quote }}
{{- end -}}
{{- end -}}

{{- define "kumi.componentContext" -}}
{{- $c := .component -}}
{{- $inherit := ne (toString $c.inheritConfig) "false" -}}
{{- $env := include "kumi.envMap" (dict "root" .root "inherit" $inherit "runMode" $c.runMode "config" $c.config) | fromYaml -}}
{{- $secret := include "kumi.secretMap" (dict "root" .root "inherit" $inherit "secretEnv" $c.secretEnv) | fromYaml -}}
{{- $files := deepCopy ($c.files | default dict) -}}
{{- if $inherit -}}
{{- $files = mergeOverwrite (deepCopy (.root.Values.files | default dict)) $files -}}
{{- end -}}
{{- toYaml (dict "env" $env "secret" $secret "files" $files) -}}
{{- end -}}
