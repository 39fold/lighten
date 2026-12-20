package engine

// These are fabricated source pages in discovery order. Only the rendered
// pixels go to OCR. The separate answer key never becomes a source.
Patient_Page :: struct {
	documentId, documentDate: string,
	lines: [4]string,
}

Patient_Demo :: struct {
	title, question: string,
	pages: [12]Patient_Page,
}

patient_demo :: proc() -> Patient_Demo {
	return {
		title = "Patient A · Three years of cardiac care (fictional)",
		question = "Build a short dated timeline for Patient A. What was suspected, confirmed or ruled out? Which procedures were planned, cancelled or completed? Resolve the admission weight discrepancy and identify what remains uncertain. Cite each finding.",
		pages = {
			{"Cath lab note", "2024-04-15", {
				"Device closure was cancelled on 15 April 2024.",
				"The patient had a fever on arrival.",
				"The catheter was not inserted.",
				"No device was implanted.",
			}},
			{"GP referral", "2023-01-12", {
				"This teenager reports tiring during school sports.",
				"A murmur was heard at review.",
				"History of childhood wheeze, now resolved.",
				"Possible ventricular septal defect. Please assess.",
			}},
			{"Surgical admission", "2024-09-16", {
				"Admitted for surgery tomorrow.",
				"Weight on admission recorded as 46.2 kg.",
				"Height 158 cm. No fever today.",
				"Parent queries the weight on the admission form.",
			}},
			{"Operation note", "2024-09-17", {
				"Surgical patch closure completed on 17 September 2024.",
				"The atrial septal defect was closed with a patch.",
				"No catheter device was used.",
				"Transferred to intensive care after surgery.",
			}},
			{"Diagnostic echo", "2023-02-09", {
				"Echo confirms a secundum atrial septal defect.",
				"The defect measures 14 mm.",
				"A ventricular septal defect was ruled out.",
				"Findings discussed with the family.",
			}},
			{"Discharge letter", "2024-09-25", {
				"Discharged home on 21 September 2024.",
				"Recovering after patch closure on 17 September.",
				"The school has requested a letter about absences.",
				"Outpatient review arranged.",
			}},
			{"Admission correction", "2024-09-16", {
				"Correction to the admission form at 18:30.",
				"The digits in the weight were transposed.",
				"Repeat weight 42.6 kg. Please replace 46.2 kg.",
				"Height confirmed as 158 cm.",
			}},
			{"Cardiology follow-up", "2026-01-12", {
				"Back at school. Two episodes of palpitations.",
				"An intermittent arrhythmia is suspected.",
				"A rhythm monitor was requested today.",
				"No monitor result is available yet.",
			}},
			{"Joint team review", "2024-05-08", {
				"The April catheter procedure did not go ahead.",
				"After reviewing the images we offered surgical closure.",
				"The family agreed to a patch repair.",
				"Awaiting an operation date.",
			}},
			{"Ward round", "2024-09-19", {
				"Day two after the patch repair.",
				"Now on the ward and walking to the play room.",
				"Overnight oxygen was stopped this morning.",
				"Discharge date still to be agreed.",
			}},
			{"Follow-up echo", "2025-02-20", {
				"Review after surgical closure last September.",
				"The patch is in place.",
				"No residual shunt seen on this study.",
				"Report sent to the referring team.",
			}},
			{"Booking letter", "2024-03-22", {
				"Device closure booked for 15 April 2024.",
				"Please attend the day unit with a parent.",
				"A bed has been reserved overnight.",
				"Bring this letter to the admissions desk.",
			}},
		},
	}
}
