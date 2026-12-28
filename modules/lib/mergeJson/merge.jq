# Merges the JSON documents given as input, in order: objects merge key by key, arrays join, and a later value replaces an earlier one.
def merge($a; $b):
  if ($a | type) == "object" and ($b | type) == "object" then
    reduce ($b | keys_unsorted[]) as $key ($a; .[$key] = merge($a[$key]; $b[$key]))
  elif ($a | type) == "array" and ($b | type) == "array" then
    $a + $b
  else
    $b
  end;

# A null takes away a key an earlier document set.
reduce inputs as $doc ({}; merge(.; $doc))
| walk(if type == "object" then with_entries(select(.value != null)) else . end)
