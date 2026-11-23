#!/usr/bin/env bash
# Turn output/images/disk-efi.img into a VirtualBox VDI and an OVA.
# The appliance is Linux 64-bit, 2 CPUs, 4 GB RAM, SATA/AHCI, e1000, VMSVGA, EFI.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
IMAGES=${IMAGES:-"$ROOT/output/images"}
DEST=${DEST:-"$ROOT/output/vbox"}
DISK="$IMAGES/disk-efi.img"
NAME="AI-Native-OS"

if [[ ! -f "$DISK" ]]; then
    printf 'pack-vbox.sh: EFI disk missing: %s\n' "$DISK" >&2
    exit 1
fi
if ! command -v qemu-img >/dev/null 2>&1; then
    printf 'pack-vbox.sh: qemu-img not found\n' >&2
    exit 1
fi

mkdir -p "$DEST"
rm -f "$DEST/$NAME.vdi" "$DEST/$NAME.ovf" "$DEST/$NAME.ova" "$DEST/${NAME}-disk001.vmdk"

qemu-img convert -O vdi "$DISK" "$DEST/$NAME.vdi"
vmdk="$DEST/${NAME}-disk001.vmdk"
# qemu-img's streamOptimized VMDK is rejected by VirtualBox
# (VERR_VD_VMDK_INVALID_FORMAT). VirtualBox's own converter writes one it can import.
if command -v VBoxManage >/dev/null 2>&1; then
    VBoxManage convertfromraw "$DISK" "$vmdk" --format VMDK --variant Stream
else
    printf 'pack-vbox.sh: VBoxManage not found, using qemu-img for the VMDK\n' >&2
    qemu-img convert -O vmdk -o subformat=streamOptimized "$DISK" "$vmdk"
fi

read -r capacity disk_uuid machine_uuid < <(python3 - "$DISK" "$vmdk" <<'PY'
import json, subprocess, sys, uuid
info = json.loads(subprocess.check_output(["qemu-img", "info", "--output=json", sys.argv[1]], text=True))
disk_id = uuid.uuid4()
blob = open(sys.argv[2], "rb").read(8192)
marker = b'ddb.uuid.image="'
start = blob.find(marker)
if start >= 0:
    start += len(marker)
    end = blob.find(b'"', start)
    disk_id = blob[start:end].decode("ascii")
print(info["virtual-size"], disk_id, uuid.uuid4())
PY
)

# VirtualBox 7 rejects ResourceType 24 (graphics). VMSVGA and EFI belong
# in the vbox:Machine block. The hardware items match a VirtualBox 7 export:
# CPU 3, memory 4, SATA/AHCI 20, disk 17, ethernet E1000 10.
cat > "$DEST/$NAME.ovf" <<EOF
<?xml version="1.0"?>
<Envelope ovf:version="2.0" xml:lang="en-US" xmlns="http://schemas.dmtf.org/ovf/envelope/2" xmlns:ovf="http://schemas.dmtf.org/ovf/envelope/2" xmlns:rasd="http://schemas.dmtf.org/wbem/wscim/1/cim-schema/2/CIM_ResourceAllocationSettingData" xmlns:vssd="http://schemas.dmtf.org/wbem/wscim/1/cim-schema/2/CIM_VirtualSystemSettingData" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:vbox="http://www.virtualbox.org/ovf/machine" xmlns:epasd="http://schemas.dmtf.org/wbem/wscim/1/cim-schema/2/CIM_EthernetPortAllocationSettingData.xsd" xmlns:sasd="http://schemas.dmtf.org/wbem/wscim/1/cim-schema/2/CIM_StorageAllocationSettingData.xsd">
  <References>
    <File ovf:id="file1" ovf:href="${NAME}-disk001.vmdk"/>
  </References>
  <DiskSection>
    <Info>List of the virtual disks used in the package</Info>
    <Disk ovf:capacity="${capacity}" ovf:diskId="vmdisk1" ovf:fileRef="file1" ovf:format="http://www.vmware.com/interfaces/specifications/vmdk.html#streamOptimized" vbox:uuid="${disk_uuid}"/>
  </DiskSection>
  <NetworkSection>
    <Info>Logical networks used in the package</Info>
    <Network ovf:name="NAT">
      <Description>Logical network used by this appliance.</Description>
    </Network>
  </NetworkSection>
  <VirtualSystem ovf:id="AI-Native-OS">
    <Info>A virtual machine</Info>
    <OperatingSystemSection ovf:id="102">
      <Info>The kind of installed guest operating system</Info>
      <Description>Other_64</Description>
      <vbox:OSType ovf:required="false">Linux_64</vbox:OSType>
    </OperatingSystemSection>
    <VirtualHardwareSection>
      <Info>Virtual hardware requirements for a virtual machine</Info>
      <System>
        <vssd:ElementName>Virtual Hardware Family</vssd:ElementName>
        <vssd:InstanceID>0</vssd:InstanceID>
        <vssd:VirtualSystemIdentifier>AI Native OS</vssd:VirtualSystemIdentifier>
        <vssd:VirtualSystemType>virtualbox-2.2</vssd:VirtualSystemType>
      </System>
      <Item>
        <rasd:Caption>2 virtual CPU</rasd:Caption>
        <rasd:Description>Number of virtual CPUs</rasd:Description>
        <rasd:InstanceID>1</rasd:InstanceID>
        <rasd:ResourceType>3</rasd:ResourceType>
        <rasd:VirtualQuantity>2</rasd:VirtualQuantity>
      </Item>
      <Item>
        <rasd:AllocationUnits>MegaBytes</rasd:AllocationUnits>
        <rasd:Caption>4096 MB of memory</rasd:Caption>
        <rasd:Description>Memory Size</rasd:Description>
        <rasd:InstanceID>2</rasd:InstanceID>
        <rasd:ResourceType>4</rasd:ResourceType>
        <rasd:VirtualQuantity>4096</rasd:VirtualQuantity>
      </Item>
      <Item>
        <rasd:Address>0</rasd:Address>
        <rasd:Caption>sataController0</rasd:Caption>
        <rasd:Description>SATA Controller</rasd:Description>
        <rasd:InstanceID>3</rasd:InstanceID>
        <rasd:ResourceSubType>AHCI</rasd:ResourceSubType>
        <rasd:ResourceType>20</rasd:ResourceType>
      </Item>
      <StorageItem>
        <sasd:AddressOnParent>0</sasd:AddressOnParent>
        <sasd:Caption>disk1</sasd:Caption>
        <sasd:Description>Disk Image</sasd:Description>
        <sasd:HostResource>/disk/vmdisk1</sasd:HostResource>
        <sasd:InstanceID>4</sasd:InstanceID>
        <sasd:Parent>3</sasd:Parent>
        <sasd:ResourceType>17</sasd:ResourceType>
      </StorageItem>
      <EthernetPortItem>
        <epasd:AutomaticAllocation>true</epasd:AutomaticAllocation>
        <epasd:Caption>Ethernet adapter on 'NAT'</epasd:Caption>
        <epasd:Connection>NAT</epasd:Connection>
        <epasd:InstanceID>5</epasd:InstanceID>
        <epasd:ResourceSubType>E1000</epasd:ResourceSubType>
        <epasd:ResourceType>10</epasd:ResourceType>
      </EthernetPortItem>
    </VirtualHardwareSection>
    <vbox:Machine ovf:required="false" version="1.19-linux" uuid="{${machine_uuid}}" name="AI Native OS" OSType="Linux_64" snapshotFolder="Snapshots">
      <ovf:Info>Complete VirtualBox machine configuration in VirtualBox format</ovf:Info>
      <Hardware>
        <CPU count="2">
          <PAE enabled="true"/>
          <LongMode enabled="true"/>
          <X2APIC enabled="true"/>
          <HardwareVirtExLargePages enabled="true"/>
        </CPU>
        <Memory RAMSize="4096"/>
        <Firmware type="EFI"/>
        <Chipset type="ICH9"/>
        <Boot>
          <Order position="1" device="HardDisk"/>
        </Boot>
        <Display controller="VMSVGA" VRAMSize="16"/>
        <BIOS>
          <IOAPIC enabled="true"/>
          <SmbiosUuidLittleEndian enabled="true"/>
        </BIOS>
        <Network>
          <Adapter slot="0" enabled="true" MACAddress="080027A10500" type="82540EM">
            <NAT/>
          </Adapter>
        </Network>
        <StorageControllers>
          <StorageController name="SATA" type="AHCI" PortCount="1" useHostIOCache="false" Bootable="true" IDE0MasterEmulationPort="0" IDE0SlaveEmulationPort="1" IDE1MasterEmulationPort="2" IDE1SlaveEmulationPort="3">
            <AttachedDevice type="HardDisk" hotpluggable="false" port="0" device="0">
              <Image uuid="{${disk_uuid}}"/>
            </AttachedDevice>
          </StorageController>
        </StorageControllers>
      </Hardware>
    </vbox:Machine>
  </VirtualSystem>
</Envelope>
EOF

if grep -q '<rasd:ResourceType>24</rasd:ResourceType>' "$DEST/$NAME.ovf"; then
    printf 'pack-vbox.sh: OVF still contains resource type 24\n' >&2
    exit 1
fi

(
    cd "$DEST"
    tar -cf "$NAME.ova" "$NAME.ovf" "${NAME}-disk001.vmdk"
)

printf 'pack-vbox.sh: wrote %s\n' "$DEST/$NAME.vdi"
printf 'pack-vbox.sh: wrote %s\n' "$DEST/$NAME.ova"
ls -lh "$DEST/$NAME.vdi" "$DEST/$NAME.ova"
