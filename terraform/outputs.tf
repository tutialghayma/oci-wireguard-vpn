output "instance_public_ip" {
  description = "Public IP of the VPN server."
  value       = oci_core_instance.vpn.public_ip
}

output "ssh_command" {
  description = "How to reach the server."
  value       = "ssh ubuntu@${oci_core_instance.vpn.public_ip}"
}

output "next_steps" {
  description = "What to do after apply."
  value       = <<-EOT
    1. cd ../ansible
    2. ansible-playbook -i inventory.ini playbook.yml
    3. ssh ubuntu@${oci_core_instance.vpn.public_ip} 'sudo add-device.sh <device-name>'
  EOT
}

resource "local_file" "ansible_inventory" {
  filename        = "${path.module}/../ansible/inventory.ini"
  file_permission = "0600"
  content         = <<-EOT
    [vpn]
    ${oci_core_instance.vpn.public_ip} ansible_user=ubuntu ansible_python_interpreter=/usr/bin/python3

    [vpn:vars]
    wg_port=${var.wg_port}
  EOT
}
