# These volumes must already exist. The root declaration is a preflight check.
{
  filesystems = {
    "/" = {
      uuid = "75745697-c8f7-4ec1-acfe-4758297fc736",
      type = "ext4",
    },
    "/data" = {
      uuid = "52154ddd-f269-459e-88d9-19b7dbfc2c65",
      automount = true,
    },
    "/data2" = {
      uuid = "c51e82c3-e726-4d66-ac21-9425c0c7520b",
      automount = true,
      idleTimeoutSeconds = 300,
    },
  },
}
