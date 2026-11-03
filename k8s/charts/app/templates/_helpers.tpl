{{/*
Apply homeserver security defaults to a PodSpec in place. Values set in the
PodSpec win; capabilities.add is kept alongside the default drop of ALL.
*/}}
{{- define "app.securityDefaults" -}}
{{- $podSpec := .podSpec -}}
{{- if .enabled -}}
{{- $podSecurity := mergeOverwrite (dict "seccompProfile" (dict "type" "RuntimeDefault")) (default dict $podSpec.securityContext) -}}
{{- $_ := set $podSpec "securityContext" $podSecurity -}}
{{- range $key := list "initContainers" "containers" -}}
{{- range $container := (get $podSpec $key | default list) -}}
{{- $security := default dict $container.securityContext -}}
{{- if not $security.privileged -}}
{{- $defaults := dict "allowPrivilegeEscalation" false "capabilities" (dict "drop" (list "ALL")) -}}
{{- $_ := set $container "securityContext" (mergeOverwrite $defaults $security) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}
