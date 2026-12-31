# The saved slots are numbered 1..10, A..Z. Floats live outside the tile tree.
def slot: if type == "number" then . - 1 else explode[0] - 65 + 10 end;
def occupied($ws):
  any(.slots[$ws | slot][]?; .binding.state == "bound") or
  any($live.floating[]; .workspace == $ws);

def indicator($display; $floats; $tiled):
  if any($floats[]; .window == $live.focused) then "floating"
  elif $display.fullscreen_layout then "fullscreen"
  elif ($floats | length) > 0 and ($tiled | not) then "floating"
  # A manually rotated split no longer has auto_axis, even after it
  # rotates back to horizontal. The insertion mode itself never changes.
  elif $display.axis == "vertical" then "rows"
  elif $layout == "columns" or
    ($tiled and (.layouts[$display.workspace | slot].root.Split | . != null and .auto_axis != true))
    then "columns"
  else "tiled" end;

$screens[] as $screen |
($live.displays[] | select(.id == $screen.uuid)) as $display |
$display.workspace as $active |
if $scroll != 0 then
  select($screen.id == $scroll and ($active | type) == "number") |
  [range(1;11) as $n | select($n <= 5 or $n == $active or occupied($n)) | $n] |
  .[([0, (index($active) - $delta), length - 1] | sort)[1]] | select(. != $active)
else
  [$live.floating[] | select(.workspace == $active and .parked_original_frame == null)] as $floats |
  any($live.tiles[]; .workspace == $active) as $tiled |
  indicator($display; $floats; $tiled) as $icon |
  # Switching between two windows of one app may change neither the saved
  # slots nor the frontmost app. Only mixed workspaces need a focus refresh.
  (($floats | length) > 0 and $tiled) as $mixed |
  ("B", "E", "S", "T", range(1;11)) as $ws |
  [$screen.id, $ws, occupied($ws), (if $ws == $active then $icon else "-" end), $mixed] | @tsv
end
