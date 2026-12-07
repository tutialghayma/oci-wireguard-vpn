locals {
  compartment_id = var.compartment_ocid != "" ? var.compartment_ocid : var.tenancy_ocid
  is_arm         = var.instance_shape == "VM.Standard.A1.Flex"
}

data "oci_identity_availability_domains" "ads" {
  compartment_id = var.tenancy_ocid
}

# Latest official Ubuntu 24.04 image compatible with the chosen shape.
data "oci_core_images" "ubuntu" {
  compartment_id           = local.compartment_id
  operating_system         = "Canonical Ubuntu"
  operating_system_version = "24.04"
  shape                    = var.instance_shape
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
}

resource "oci_core_vcn" "vpn" {
  compartment_id = local.compartment_id
  cidr_blocks    = ["10.0.0.0/16"]
  display_name   = "${var.project_name}-vcn"
  dns_label      = "vpn"
}

resource "oci_core_internet_gateway" "vpn" {
  compartment_id = local.compartment_id
  vcn_id         = oci_core_vcn.vpn.id
  display_name   = "${var.project_name}-igw"
}

resource "oci_core_route_table" "vpn" {
  compartment_id = local.compartment_id
  vcn_id         = oci_core_vcn.vpn.id
  display_name   = "${var.project_name}-rt"

  route_rules {
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
    network_entity_id = oci_core_internet_gateway.vpn.id
  }
}

resource "oci_core_security_list" "vpn" {
  compartment_id = local.compartment_id
  vcn_id         = oci_core_vcn.vpn.id
  display_name   = "${var.project_name}-sl"

  # Outbound: the VPN server must be able to reach the internet for its clients.
  egress_security_rules {
    destination = "0.0.0.0/0"
    protocol    = "all"
  }

  # SSH, restricted to ssh_allowed_cidr (set your own IP/32).
  ingress_security_rules {
    protocol = "6" # TCP
    source   = var.ssh_allowed_cidr

    tcp_options {
      min = 22
      max = 22
    }
  }

  # WireGuard, open to the world (required: phones roam).
  ingress_security_rules {
    protocol = "17" # UDP
    source   = "0.0.0.0/0"

    udp_options {
      min = var.wg_port
      max = var.wg_port
    }
  }

  # ICMP path MTU discovery; without it some networks break VPN throughput.
  ingress_security_rules {
    protocol = "1" # ICMP
    source   = "0.0.0.0/0"

    icmp_options {
      type = 3
      code = 4
    }
  }
}

resource "oci_core_subnet" "vpn" {
  compartment_id             = local.compartment_id
  vcn_id                     = oci_core_vcn.vpn.id
  cidr_block                 = "10.0.0.0/24"
  display_name               = "${var.project_name}-subnet"
  dns_label                  = "vpn"
  route_table_id             = oci_core_route_table.vpn.id
  security_list_ids          = [oci_core_security_list.vpn.id]
  prohibit_public_ip_on_vnic = false
}

resource "oci_core_instance" "vpn" {
  compartment_id      = local.compartment_id
  availability_domain = data.oci_identity_availability_domains.ads.availability_domains[var.availability_domain_number].name
  display_name        = "${var.project_name}-server"
  shape               = var.instance_shape

  # shape_config is only valid for flexible shapes (A1.Flex).
  dynamic "shape_config" {
    for_each = local.is_arm ? [1] : []
    content {
      ocpus         = var.a1_ocpus
      memory_in_gbs = var.a1_memory_gb
    }
  }

  source_details {
    source_type = "image"
    source_id   = data.oci_core_images.ubuntu.images[0].id
    # 47 GB boot volume: within the 200 GB Always Free block storage allowance.
  }

  create_vnic_details {
    subnet_id        = oci_core_subnet.vpn.id
    assign_public_ip = true # ephemeral public IP: free, and disappears with the instance
    display_name     = "${var.project_name}-vnic"
  }

  metadata = {
    ssh_authorized_keys = var.ssh_public_key
  }
}
