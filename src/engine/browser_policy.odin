package engine

import "core:encoding/json"
import "core:math"

Crop :: struct {x, y, w, h: int}
// Keep malformed JS numbers as JSON until validated: null is not zero, and
// fractional/out-of-range values must not be coerced to integers by the host.
crop_from_json :: proc(value: json.Value, width, height: int) -> (Crop, string) {
	o, ok := value.(json.Object)
	if !ok || len(o) != 4 || width <= 0 || height <= 0 || width > MAX_SOURCE_PIXELS || height > MAX_SOURCE_PIXELS/width {return {}, "Invalid crop or source dimensions."}
	result: Crop
	for key, i in ([]string{"x", "y", "w", "h"}) {
		n, typed := o[key].(f64)
		if !typed || math.is_nan(n) || math.is_inf(n) || n < 0 || n > f64(MAX_SOURCE_PIXELS) || n != math.floor(n) {return {}, "Crop must use whole pixels inside the source image."}
		([]^int{&result.x, &result.y, &result.w, &result.h})[i]^ = int(n)
	}
	if result.w < 1 || result.h < 1 || result.w > width || result.h > height || result.x > width-result.w || result.y > height-result.h {return {}, "Crop must fit within the current image."}
	return result, ""
}
Source_Navigation :: struct {previousId, nextId: string, position, total: int}
source_navigation :: proc(record: Record, capture_id: string) -> Source_Navigation {
	index := capture_index(record, capture_id)
	if index < 0 {return {}}
	result: Source_Navigation
	previous := ""
	for source in record.captures {
		if !same_source(source, record.captures[index]) {continue}
		result.total += 1
		if source.id == capture_id {result.position, result.previousId = result.total, previous}
		else if result.position > 0 && result.nextId == "" {result.nextId = source.id}
		previous = source.id
	}
	return result
}
