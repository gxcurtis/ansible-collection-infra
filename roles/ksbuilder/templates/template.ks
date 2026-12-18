lang en_US.UTF-8
keyboard --vckeymap=us --xlayouts='us'
timezone Etc/UTC --utc
timesource --ntp-server=time.nist.gov
text
reboot
firstboot --disable
eula --agreed

network --bootproto=dhcp --device=link --activate --noipv6 --nameserver=9.9.9.9,8.8.8.8,1.1.1.1
firewall --enable --ssh

selinux --enforcing
rootpw --iscrypted $6$WrwJt9fi5X098OFF$8kk5hTJivWzW8N.I3q9cfzd3AgDJ0Pl5P3G32j0GCFCbe3T/jWrZv5pvSN/tXazPNbNf2m13uokDx1DB2osV41
 
bootloader --location=mbr --append="fips=1 audit=1 audit_backlog_limit=8192" --iscrypted --password=grub.pbkdf2.sha512.10000.F5DB9367FFDEBD667617CB0A36DC8FE82ACA984D8DBDB3A076B246B600D03092B45E2E5A7CF39689A406BB4756532D5945DD30672B5AB2BF4F3CAED9C8AE9A1F.ADCD49FA5D1832B4E77A8DF56DD8A0327DCF22BAC3A2DB14B96918689D49EFC280BC85BBD5DDA90015131A62A3946233960CDA5465FB7EF59320C92E856C493B # Bootloader superuser: bootadmin

user --name=ansible --password=$6$PxjR7JUgVNdDwPOI$hsbU7eAYlFHrz6aP4K6JwL5/megteCu..Hvyym0ch0CEETOtFpentVzM9NuE3X8I2sOzhNhECkltDSQwl5UXX1 --iscrypted --homedir=/home/ansible --shell=/bin/bash --gecos='Ansible Admin' --groups=wheel

%include /tmp/part-include

%pre --interpreter=/usr/bin/bash --log=/tmp/pre-kickstart.log --erroronfail

partfile="/tmp/part-include"
ignore_label=INSTALL
vgname=os

# Sizes in MiB
bootefi_size=600
boot_size=1024

# Min/Max disk size in bytes
(( MIN_SIZE = 53242494976 )) # 49 G
(( MAX_SIZE = 2199023255552 )) # 2048 G

lv_root=("/" "root" "xfs" 20480)
lv_home=("/home" "home" "xfs" 10240)
lv_scratch=("/scratch" "scratch" "xfs" 2048)
lv_tmp=("/tmp" "tmp" "xfs" 2048)
lv_var=("/var" "var" "xfs" 2048)
lv_vartmp=("/var/tmp" "vartmp" "xfs" 2048)
lv_varlog=("/var/log" "varlog" "xfs" 2048)
lv_journal=("/var/log/journal" "journal" "xfs" 2048)
lv_audit=("/var/log/audit" "audit" "xfs" 2048)
lv_swap=("swap" "swap" "swap" 4096)

# Array of logical volume arrays
LOGVOLS=(lv_root  lv_home  lv_scratch  lv_tmp  lv_var  lv_vartmp  lv_varlog  lv_journal  lv_audit  lv_swap)

# Output logical volumes defined in LOGVOLS
emit_lvm() {
  # Grow LVM storage up to 80% storage capacity
  local disk_size="$1"
  local percent=80
  local percent_size=$(( disk_size / (1024 * 1024) * percent / 100 ))
  local baseline_size=$(( MIN_SIZE / (1024 * 1024) ))
  local scale_factor=$(( percent_size * 4 / baseline_size ))
printf '%s\n' "volgroup $vgname pv.01"

for logvol in "${LOGVOLS[@]}"; do
  local -n lv="$logvol"

  # Scale up logical volume by calculated factor (lv[3] = size)
  (( scale_factor > 4 )) && (( lv[3] = (lv[3] / 4) * scale_factor ))

  printf 'logvol %s --vgname=%s --name=%s --fstype=%s --size=%s\n' \
    "${lv[0]}" \
    "${vgname}" \
    "${lv[1]}" \
    "${lv[2]}" \
    "${lv[3]}"
done
}

# Output single disk partition scheme
emit_single() {
    test -n "$1" || exit 1
    local os_disk="$1"

    cat << EOF
ignoredisk --only-use=$os_disk
clearpart --all --initlabel --drives=$os_disk
zerombr

part /boot/efi --fstype=efi --size=$bootefi_size --ondisk=$os_disk
part /boot --fstype=xfs --size=$boot_size --ondisk=$os_disk
part pv.01 --fstype=lvmpv --size=1 --grow --ondisk=$os_disk --encrypted --passphrase=install

EOF
}

# Output double disk raid 1 partition scheme
emit_raid1() {
    test -n "$1" || exit 1
    test -n "$2" || exit 2
    local os_disk1="$1"
    local os_disk2="$2"

    cat << EOF
ignoredisk --only-use=$os_disk1,$os_disk2
clearpart --all --initlabel --drives=$os_disk1,$os_disk2
zerombr

part raid.01 --size=$bootefi_size --ondisk=$os_disk1
part raid.02 --size=$bootefi_size --ondisk=$os_disk2
raid /boot/efi --device=md0 --level=1 --fstype=efi raid.01 raid.02

part raid.11 --size=$boot_size --ondisk=$os_disk1
part raid.12 --size=$boot_size --ondisk=$os_disk2
raid /boot --device=md1 --level=1 --fstype=xfs raid.11 raid.12

part raid.21 --size=1 --grow --ondisk=$os_disk1
part raid.22 --size=1 --grow --ondisk=$os_disk2
raid pv.01 --device=md2 --level=1 --fstype=lvmpv raid.21 raid.22 --encrypted --passphrase=install

EOF
}

# Get install disk by label to ignore it
get_install_disk() {
    local device parent
    device="$(readlink -f /dev/disk/by-label/"$ignore_label")" || return 1
    parent="$(lsblk -no PKNAME "$device")" || return 1

    if [[ -n "$parent" ]]; then
        device="$parent"
    else
        device="${device##*/}"
    fi

    printf '%s' "$device" 
}

install_disk="$(get_install_disk)"
filtered_disks=()
smallest_disk=''
smallest_disk_size=0

# Filter for qualified disks
while read -r name size removable; do
    [[ "$install_disk" != "$name" ]] || continue
    ((removable == 0)) || continue
    [[ "$name" =~ ^(vd|sd|nvme) ]] || continue
    (( MIN_SIZE <= size && size <= MAX_SIZE )) || continue

    if (( smallest_disk_size == 0 || size < smallest_disk_size )); then
    # Set initial smallest disk
        smallest_disk="$name"
        smallest_disk_size="$size"
        filtered_disks=("$smallest_disk")
    elif (( smallest_disk_size == size )); then
        filtered_disks+=("$name")
    else
        continue
    fi
done < <(lsblk -ndbo NAME,SIZE,RM)

num_disks="${#filtered_disks[@]}"

if [[ $num_disks -lt 1 ]]; then
    printf 'ERROR: NO DISKS FOUND!\n'
    exit 1
elif [[ $num_disks -eq 1 ]]; then
    emit_single "${filtered_disks[0]}" > "$partfile"
else
    emit_raid1 "${filtered_disks[0]}" "${filtered_disks[1]}" > "$partfile"
fi

emit_lvm "$smallest_disk_size" >> "$partfile"

%end

%packages --ignoremissing
@core
ansible-core
bash-completion
bind-utils
curl
git
info
man-db
man-pages
nfs-utils
nmap-ncat
openscap-scanner
openssl
policycoreutils-python-utils
python3
python3-pip
rsync
scap-security-guide
tcpdump
tmux
vim-enhanced

%end

%addon org_fedora_oscap
  content-type = scap-security-guide
  profile = xccdf_org.ssgproject.content_profile_stig
%end

%post --interpreter=/usr/bin/bash --log=/root/post-kickstart.log

systemctl enable serial-getty@ttyS0.service

echo "ansible ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/ansible

# Reconfigure grub bootloader user from default 'root'
sed -i \
    -e 's/set superusers="root"/set superusers="bootadmin"/' \
    -e 's/password_pbkdf2 root /password_pbkdf2 bootadmin /' \
    /etc/grub.d/01_users

if [ -d /sys/firmware/efi ]; then
    grub2-mkconfig -o /etc/grub2-efi.cfg
else
    grub2-mkconfig -o /etc/grub2.cfg
fi

# Configure firewalld default zone
target_zone=drop
services=$(firewall-offline-cmd --list-services)
ports=$(firewall-offline-cmd --list-ports)

for service in $services; do
    firewall-offline-cmd --zone="$target_zone" --add-service="$service"
done

for port in $ports; do
  firewall-offline-cmd --zone="$target_zone" --add-port="$port"
done

firewall-offline-cmd --set-default-zone="$target_zone"

# Update OpenSSH Ciphers + MACs per DISA STIG
ssh_crypto_config=/etc/crypto-policies/back-ends/openssh.config
if [[ -f $ssh_crypto_config ]]; then
   cp "$ssh_crypto_config" "${ssh_crypto_config}.bak" || exit 1

   if sed -E -i \
      -e 's/^[#[:space:]]*Ciphers[[:space:]]+.*$/Ciphers aes256-ctr,aes192-ctr,aes128-ctr,aes256-gcm@openssh.com,aes128-gcm@openssh.com/g' \
      -e 's/^[#[:space:]]*MACs[[:space:]]+.*$/MACs hmac-sha2-512,hmac-sha2-256,hmac-sha2-512-etm@openssh.com,hmac-sha2-256-etm@openssh.com/g' \
      "$ssh_crypto_config"
   then
      echo "Processed OpenSSH Ciphers & MACs: $ssh_crypto_config"
   fi
else
   echo "ERROR: file not found $ssh_crypto_config"
fi

# Update OpenSSH Server Ciphers + MACs per DISA STIG
sshserver_crypto_config=/etc/crypto-policies/back-ends/opensshserver.config
if [[ -f $sshserver_crypto_config ]]; then
   cp "$sshserver_crypto_config" "${sshserver_crypto_config}.bak"

   if sed -E -i \
      -e 's/-oCiphers=[[:graph:]]+/-oCiphers=aes256-ctr,aes192-ctr,aes128-ctr,aes256-gcm@openssh.com,aes128-gcm@openssh.com/g' \
      -e 's/-oMACs=[[:graph:]]+/-oMACs=hmac-sha2-512,hmac-sha2-256,hmac-sha2-512-etm@openssh.com,hmac-sha2-256-etm@openssh.com/g' \
      "$sshserver_crypto_config"
   then
      echo "Processed OpenSSH Server Ciphers & MACs: $sshserver_crypto_config"
   fi
else
   echo "ERROR: file not found $sshserver_crypto_config"
fi

# Update GnuTLS Crypto Policy
gnutls_crypto_config=/etc/crypto-policies/back-ends/gnutls.config
if [[ -f $gnutls_crypto_config ]]; then
   cp "$gnutls_crypto_config" "${gnutls_crypto_config}.bak" || exit 1

   if sed -E -i \
      -e 's/\+VERS-ALL(:-VERS-[A-Z]+[0-9]+\.[0-9]+)+/+VERS-ALL:-VERS-DTLS0.9:-VERS-SSL3.0:-VERS-TLS1.0:-VERS-TLS1.1:-VERS-DTLS1.0/g' \
      "$gnutls_crypto_config"
   then
      echo "Processed GnuTLS Crypto Policy: $gnutls_crypto_config"
   fi
else
   echo "ERROR: file not found $gnutls_crypto_config"
fi

# PW Quality 3 retries
if sed -i -E \
    's/^[[:space:]]*#?[[:space:]]*retry[[:space:]]*=.*/retry = 3/' \
    /etc/security/pwquality.conf
then
  echo "Processed pwquality.conf to include retry=3"

%end

