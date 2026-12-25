{
  hardware = {
    architecture = 'X86_64,
    release = 13,
    noSwap = true,
  },

  boot = {
    efi = true,
    keepEntries = 5,
    intelMicrocode = true,
    initrdModules = ["xhci_pci", "ahci", "nvme", "usbhid", "usb_storage", "sd_mod", "sr_mod"],
    kernelModules = ["kvm-intel", "br_netfilter", "bridge", "veth", "xt_nat", "nf_conntrack"],
  },
}
