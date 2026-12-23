class_name HostRole
extends RefCounted


## Returns 0 when nobody can host.
static func pick(current_host: int, peers_in_join_order: Array[int], player_hosted: bool) -> int:
	if player_hosted:
		return 1
	if current_host in peers_in_join_order:
		return current_host
	if peers_in_join_order.is_empty():
		return 0
	return peers_in_join_order[0]
