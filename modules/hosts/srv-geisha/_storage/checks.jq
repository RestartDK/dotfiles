def require($ok; $message): if $ok then . else error($message) end;

def uuid:
  test("\\A[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\\z")
  and . != "00000000-0000-0000-0000-000000000000"
  and . != "ffffffff-ffff-ffff-ffff-ffffffffffff";

def inventory($product; $bios):
  require($bios; "legacy BIOS required")
  | require(all(.product_uuid, .root_uuid, .data_uuid; uuid); "invalid inventory UUID")
  | require(.product_uuid == ($product | ascii_downcase); "wrong machine")
  | require(.root_uuid != .data_uuid; "root and data UUIDs coincide")
  | .system_disk as $disk
  | require(($disk | test("\\A/dev/disk/by-(id|path)/[a-zA-Z0-9][a-zA-Z0-9_.:+-]*\\z")) and
            (.root_partition | startswith($disk) and (ltrimstr($disk) | test("\\A-part[1-9][0-9]*\\z")));
            "expected a stable system disk and its explicit partition");

def layout($table; $parts; $root; $others):
  [$table | split("\n")[] | [scan("\\S+")] | select(length > 0)
   | require(length == 4 and (.[3] | test("^[1-9][0-9]*$")); "invalid partition table")
   | {start: (.[0] | tonumber), kind: (.[1] | ascii_downcase), scheme: .[2], nr: .[3]}] as $entries
  | require(($entries | map(.start) | sort) == ($parts | map(.start) | sort) and
            ($entries | unique_by(.start) | length) == ($parts | length) and
            ($entries | unique_by(.nr) | length) == ($parts | length) and
            ($entries | unique_by(.scheme) | length) == 1; "kernel and on-disk partitions differ")
  | if $entries[0].scheme == "gpt" then
      INDEX($entries[]; .start) as $by_start
      | "21686148-6449-6e6f-744e-656564454649" as $bios
      | "c12a7328-f81f-11d2-ba4b-00a0c93ec93b" as $efi
      | [$others[] | . + $by_start[.start | tostring]] as $aux
      | ($aux | map(select(.kind == $bios))) as $boot
      | ($aux | map(select(.kind == $efi))) as $esp
      | require(($by_start[$root.start | tostring].kind | . != $bios and . != $efi) and
                ($boot | length) == 1 and $boot[0].fstype == null and $boot[0].size >= 1048576 and
                ($esp | length) <= 1 and ($aux | length) == 1 + ($esp | length);
                "expected one BIOS boot partition, root and at most one ESP")
      # Fedora's hybrid image keeps the ESP unused, even on the running system.
      | require($esp == [] or ($esp[0].nr == "14" and $boot[0].nr == "15" and
                $esp[0].fstype == "vfat" and $esp[0].size == 64*1048576 and
                all($esp[0].mountpoints[]; . == null)); "unexpected or mounted EFI partition")
    else
      require($entries[0].scheme == "dos" and $others == [] and $root.start >= 2048;
              "expected BIOS-ready MBR layout")
    end
  | .disk.pttype = $entries[0].scheme
  | .root.parttype = ($entries[] | select(.start == $root.start) | .kind);

def disks($spec; $disk_id; $root_id; $data_id; $rescue; $prepared; $detached; $table):
  1073741824 as $gib
  | .blockdevices as $rows
  | INDEX($rows[]; .["maj:min"]) as $by_id
  | $by_id[$disk_id] as $disk
  | $by_id[$root_id] as $root
  | $by_id[$data_id] as $data
  | require(($rows | length) == ($by_id | length) and $disk.type == "disk" and
            $root.type == "part" and $root.pkname == $disk.kname; "wrong system or root ancestry")
  | require($disk.size >= 37*$gib and $disk.size <= 40*$gib and $root.size > 0 and
            $root.size < $disk.size and $disk.ro == false and $root.ro == false and $disk.fstype == null;
            "unexpected system disk size or layout")
  | require([$rows[] | select(.uuid == $spec.root_uuid)] == [$root]; "wrong or ambiguous root filesystem")
  | [$rows[] | select(.uuid == $spec.data_uuid)] as $matches
  | if $detached then
      require($data_id == "" and $matches == [] and [$rows[] | select(.type == "disk")] == [$disk];
              "detach the volume and every other disk before system preparation or installation")
    else
      require($disk_id != $data_id and $matches == [$data] and $data.type == "disk" and
              $data.pttype == null and $data.fstype == "ext4" and $data.size >= 59*$gib and $data.size <= 61*$gib;
              "expected the separate, unique ext4 data volume")
    end
  | [$rows[] | select(.pkname == $disk.kname)] as $parts
  | ($parts - [$root]) as $others
  | ($parts + [$data | values]) as $leaves
  | require(all($parts[]; .type == "part") and
            all($rows[]; .pkname as $parent | all($leaves[]; .kname != $parent)); "unexpected holders or partitions")
  | require(all($disk, $leaves[]; (.mountpoints | type == "array")); "missing mount information")
  | require(($rescue | not) or all($disk, $leaves[]; all(.mountpoints[]; . == null));
            "target already mounted or in use")
  | {disk: $disk, root: $root, data: $data}
  | if $prepared then
      require($root.fstype == "ext4" and $root.size >= 32*$gib and
              [$rows[] | select(.label == "GEISHA_ROOT")] == [$root]; "invalid or ambiguous prepared root")
      | layout($table; $parts; $root; $others)
    else . end;

def mounted($path; $id; $mode):
  [split("\n")[] | split(" ") | select(.[4] == $path)]
  | require(length == 1; "missing or stacked mount") | .[0]
  | index("-") as $sep
  | (.[5] | split(",")) as $flags
  | (.[$sep + 3] | split(",")) as $fsflags
  | require(.[2:4] == [$id, "/"] and .[$sep + 1] == "ext4" and
            ($flags | index($mode)) and ($fsflags | index($mode)); "wrong mount source, type or mode")
  | require($path != "/srv/geisha" or (($flags | index("nosuid")) and ($flags | index("nodev")));
            "unsafe volume mount options")
  | require($mode == "rw" or ($fsflags | index("noload") or index("norecovery")); "journal replay not disabled");
