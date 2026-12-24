{{- define "kumi-network.labels" -}}
app.kubernetes.io/name: kumi-network
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: kumi
{{- end -}}

{{/* The namespace of a peer that is made of pods. */}}
{{- define "kumi-network.namespace" -}}
{{- .namespace | default "kumi" -}}
{{- end -}}

{{/* One end of a rule, as the "from" or "to" of a NetworkPolicy, for the peers named in .names. */}}
{{- define "kumi-network.peers" -}}
{{- $out := list -}}
{{- range $name := .names -}}
{{- $peer := index $.root.Values.peers $name | required (printf "the flow %s names the peer %s, which does not exist" $.flow $name) -}}
{{- if $peer.selector -}}
{{- $out = append $out (dict "namespaceSelector" (dict "matchLabels" (dict "kubernetes.io/metadata.name" (include "kumi-network.namespace" $peer))) "podSelector" $peer.selector) -}}
{{- else -}}
{{- range $cidr := required (printf "the peer %s has neither a selector nor cidrs" $name) $peer.cidrs -}}
{{- $v6 := contains ":" $cidr -}}
{{- $except := list -}}
{{- range $e := $peer.except -}}{{- if eq $v6 (contains ":" $e) -}}{{- $except = append $except $e -}}{{- end -}}{{- end -}}
{{- $block := dict "cidr" $cidr -}}
{{- if $except -}}{{- $_ := set $block "except" $except -}}{{- end -}}
{{- $out = append $out (dict "ipBlock" $block) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- toJson $out -}}
{{- end -}}

{{/* A port is a number or a range: 1024-65535. */}}
{{- define "kumi-network.ports" -}}
{{- $out := list -}}
{{- range . -}}
{{- $range := splitList "-" (toString .) -}}
{{- $port := dict "protocol" "TCP" "port" (first $range | int) -}}
{{- if gt (len $range) 1 -}}{{- $_ := set $port "endPort" (last $range | int) -}}{{- end -}}
{{- $out = append $out $port -}}
{{- end -}}
{{- toJson $out -}}
{{- end -}}
