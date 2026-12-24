extends RefCounted
## The part of bench.gd about properties, apart because the handwritten Blood node has none.


static func property_update(node: TendonProbe, count: int) -> bool:
	for i in count:
		node.value = i
	return node.value == count - 1


static func property_read(node: TendonProbe, count: int) -> bool:
	node.value = 42
	var sum := 0
	for i in count:
		sum += node.value
	return sum == 42 * count
