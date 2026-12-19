class_name CatSilhouette
extends RefCounted
## Procedural feline identifiers for the cat mount: splayed ear blades and a curled tail, added
## on top of the existing rig and material (no new art, no new GLB).


static func attach(model: Node) -> void:
	CatEarAccents.attach(model)
	var skeleton := model.find_child("Skeleton3D", true, false) as Skeleton3D
	if skeleton != null and skeleton.get_node_or_null("TailCurl") == null:
		CatTailCurl.attach(skeleton)
