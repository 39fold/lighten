package engine

import "core:strings"
import "core:unicode"

OCR_Word :: struct {text: string, bbox: Box}
OCR_Line :: struct {words: []OCR_Word}
OCR_Paragraph :: struct {lines: []OCR_Line}
OCR_Block :: struct {paragraphs: []OCR_Paragraph}
OCR_Data :: struct {text: string, words: []OCR_Word, blocks: []OCR_Block}

words_from_ocr :: proc(data: OCR_Data, width, height: int) -> []Word {
	raw := data.words
	if len(raw) == 0 {
		flattened: [dynamic]OCR_Word
		for block in data.blocks {
			for paragraph in block.paragraphs {
				for line in paragraph.lines {
					append(&flattened, ..line.words)
				}
			}
		}
		raw = flattened[:]
	}

	// Tesseract returns words in reading order. Advance both cursors even
	// when a box is unusable, so its text cannot steal the next word's box.
	result := make([dynamic]Word, 0, len(raw))
	cursor, units := 0, 0
	for word in raw {
		if word.text == "" {continue}
		index := strings.index(data.text[cursor:], word.text)
		if index < 0 {continue}

		start := cursor + index
		first := units + utf16_length(data.text[cursor:start])
		cursor = start + len(word.text)
		units = first + utf16_length(word.text)
		if valid_box(word.bbox, width, height) {
			append(&result, Word{word.text, first, units, word.bbox})
		}
	}
	return result[:]
}

evidence_boxes :: proc(record: Record, candidate_id, capture_id: string) -> []Box {
	i := candidate_index(record, candidate_id)
	j := capture_index(record, capture_id)
	if i < 0 || j < 0 || !contains(record.candidates[i].captureIds, capture_id) {
		return nil
	}
	candidate, cap := record.candidates[i], record.captures[j]
	normalized := normalized_offsets(cap.text)
	needle := normalize(candidate.snippet)
	if needle == "" {
		return nil
	}
	spans: [dynamic]Span
	for offset := 0; offset < len(normalized.text); {
		index := strings.index(normalized.text[offset:], needle)
		if index < 0 {
			break
		}
		index += offset
		start := normalized.offsets[index]
		end := normalized.offsets[index+len(needle)-1]+1
		for end < len(cap.text) && cap.text[end]&0xc0 == 0x80 {
			end += 1
		}
		append(&spans, Span{utf16_length(cap.text[:start]), utf16_length(cap.text[:end])})
		offset = index+1
	}
	result: [dynamic]Box
	for word in cap.words {
		low, high := 0, len(spans)
		for low < high {
			middle := (low+high)/2
			if spans[middle].end <= word.start {
				low = middle+1
			} else {
				high = middle
			}
		}
		if low < len(spans) && spans[low].start < word.end {
			append(&result, word.bbox)
		}
	}
	return result[:]
}

Text_Context :: struct {letters, words: int, poor: bool, cues: [3]bool}
text_context :: proc(capture: Capture) -> Text_Context {
	s := capture.text
	result: Text_Context
	if n, ok := capture.confidence.?; ok {
		result.poor = n < 50
	}
	in_word := false
	for r in s {
		letter := unicode.is_letter(r)
		if letter {
			result.letters += 1
			if !in_word {
				result.words += 1
			}
			in_word = true
		} else if r != '\'' && r != '’' && r != '-' {
			in_word = false
		}
	}
	result.cues[0] = len(regex_matches(s, `\b(?:clinical (?:history|context)|past medical history|presenting complaint|(?:operation|operative|clinic|discharge|radiology|pathology|referral) (?:note|report|letter|summary)|echocardiogram|pre[- ]operative assessment)\b`)) > 0
	result.cues[1] = has_terms(s, []string{"cardiac", "coronary", "ventricular", "tetralogy", "fallot", "pulmonary", "regurgitation", "stenosis", "arrhythmia", "endocarditis", "catheterisation", "catheterization", "bioprosthetic", "seizure", "seizures", "diabetes", "asthma", "eczema", "dermatitis", "erythematous", "fracture", "migraine", "antibiotic", "antibiotics", "hydrocortisone"})
	result.cues[2] = len(regex_matches(s, `\b(?:(?:blood pressure|BP)\s*[:=]?\s*[0-9]{2,3}\s*/\s*[0-9]{2,3}|(?:heart rate|HR)\s*[:=]?\s*[0-9]{2,3}\s*bpm|(?:oxygen saturation|SpO[2₂])\s*[:=]?\s*[0-9]{2,3}\s*%|(?:body\s+)?weight\s*(?::|=|is|of)?\s*[0-9]+(?:\.[0-9]+)?\s*kg|(?:body\s+)?height\s*(?::|=|is|of)?\s*[0-9]+(?:\.[0-9]+)?\s*(?:cm|m)\b)`)) > 0
	return result
}

assess_capture :: proc(record: Record, capture_id: string) -> (Assessment, string) {
	index := capture_index(record, capture_id)
	if index < 0 {
		return {}, "Choose a captured image to assess."
	}
	capture := record.captures[index]
	current := text_context(capture)
	cues: [3]bool
	for cap in record.captures {
		if !same_source(cap, capture) {
			continue
		}
		ctx := text_context(cap)
		if ctx.poor || ctx.letters < 12 || ctx.words < 3 {
			continue
		}
		for cue, i in ctx.cues {
			cues[i] = cues[i] || cue
		}
	}
	count := 0
	for cue in cues {
		if cue {
			count += 1
		}
	}
	clinical := count >= 2
	sparse := current.letters < 12 || current.words < 3
	if current.poor || sparse && !clinical {
		return {"insufficient_text", "Couldn’t read enough reliable text. Try a clearer image or adjust the crop. Any extracted text has been kept."}, ""
	}
	unrelated := current.words >= 40 && !current.cues[0] && !current.cues[1] && !current.cues[2]
	if !clinical || unrelated {
		return {"uncertain_context", "This view may not contain a medical record. Check the selected window or document area. The text has been kept; you can inspect it and continue."}, ""
	}
	for c in record.candidates {
		if candidate_source(c, capture) {
			return {"audit_evidence", "Text read; candidate audit passages are available for human review."}, ""
		}
	}
	return {"clinical_no_audit_matches", "Clinical context was detected, but no relevant audit fields were identified. You can inspect the text and attach evidence manually."}, ""
}
