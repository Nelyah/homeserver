# Check the declaration before serializing it into the opaque /etc/svc/services.json file.
let Nullable = fun contract =>
  std.contract.any_of [std.contract.from_predicate (fun value => value == null), contract]
in
let Absolute = std.string.Matches "^/" in
let Kubernetes = {
  namespace | std.string.NonEmpty,
  deployments | Array std.string.NonEmpty | default = [],
  pvcs | Array std.string.NonEmpty | default = [],
}
in
let Count = Nullable std.number.Nat in
let Retention = {
  last | Count | default = null,
  hourly | Count | default = null,
  daily | Count | default = 10,
  weekly | Count | default = 4,
  monthly | Count | default = 4,
  yearly | Count | default = null,
}
in
let Command =
  std.contract.all_of [
    Array String,
    std.array.NonEmpty,
    std.contract.from_predicate (fun args => std.string.is_match "^/" (std.array.first args)),
  ]
in
let Backup = {
  enable | Bool | default = true,
  paths | Array Absolute | default = [],
  kubernetes | Nullable Kubernetes | default = null,
  tags | Array std.string.NonEmpty | default = [],
  exclude | Array String | default = [],
  preBackupCommands | Array Command | default = [],
  policy | Nullable Retention | default = {},
  restore
    | {
      tag | optional | std.string.NonEmpty,
      paths | optional | Array Absolute,
      kubernetes | optional | Nullable Kubernetes,
      target | Absolute | default = "/",
    }
    | default
    = {},
}
in
let serialize = fun id spec =>
  let cluster = spec.kubernetes in
  let overrides = spec.restore in
  let get = std.record.get_or in
  if spec.enable && spec.paths == [] && (cluster == null || cluster.pvcs == []) then
    std.fail_with "No paths or persistent volumes for %{id}"
  else
    {
      name = id,
      backup = {
        enable = spec.enable,
        paths = spec.paths,
        kubernetes = cluster,
        tags = if spec.tags == [] then [id] else spec.tags,
        exclude = spec.exclude,
        preBackupCommands = spec.preBackupCommands,
        policy = spec.policy,
      },
      restore = {
        tag = get "tag" id overrides,
        paths = get "paths" spec.paths overrides,
        kubernetes = get "kubernetes" cluster overrides,
        target = overrides.target,
      },
    }
in
fun declarations => std.record.map serialize (declarations | { _ : Backup })
