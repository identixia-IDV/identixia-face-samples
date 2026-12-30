package main

// Server-verified active liveness for Go products. It behaves exactly like liveness_server.py: the client only
// streams camera frames; the server draws the challenges, measures every frame, runs the state machine, checks
// the passive liveness of frames it chooses, and signs the verdict.
//
//	startLivenessChallenge   {}                                          -> sessionId, frameToken, guide
//	submitLivenessFrame      {input: {sessionId, frameToken, frame: {base64}}} -> prompt, progress, next frameToken
//	finishLivenessChallenge  {input: {sessionId}, options: {returnSelfie}}   -> verdict, signed result token
//	verifyLivenessResult     {input: {token}, options: {consume}}             -> valid, claims

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"math"
	"math/big"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"
)

var livenessKinds = []string{"turn", "look", "circle", "blink", "smile", "mouth"}
var livenessMovements = map[string]bool{"turn": true, "look": true, "circle": true}

// LivenessOperations are the operations LivenessService answers.
var LivenessOperations = map[string]bool{"startLivenessChallenge": true, "submitLivenessFrame": true, "finishLivenessChallenge": true, "verifyLivenessResult": true}

const livenessTokenPrefix = "ixl1"

var livenessPrompts = map[string]string{
	"no_face":                 "Place your face inside the oval",
	"multiple_faces":          "Only one person should be in view",
	"move_closer":             "Move closer",
	"move_back":               "Move a little farther away",
	"center":                  "Center your face in the oval",
	"keep_in_oval":            "Keep your face inside the oval",
	"look_straight":           "Look straight at the screen",
	"hold_still":              "Hold still",
	"relax":                   "Relax your face and look straight ahead",
	"turn-left":               "Slowly turn your head to the left",
	"turn-right":              "Slowly turn your head to the right",
	"look-up":                 "Slowly look up",
	"look-down":               "Slowly look down",
	"circle-clockwise":        "Slowly move your head in a circle",
	"circle-counterclockwise": "Slowly move your head in a circle",
	"blink":                   "Blink your eyes",
	"smile":                   "Smile",
	"mouth":                   "Open your mouth",
	"checking":                "Verifying…",
	"failed":                  "The check could not be completed",
}

// LivenessError is a request the service rejects. Code is stable; Retryable tells the client whether to send again.
type LivenessError struct {
	Code      string
	Message   string
	Retryable bool
}

func (e *LivenessError) Error() string { return e.Message }

func livenessFail(code, message string, retryable bool) *LivenessError {
	return &LivenessError{code, message, retryable}
}

// LivenessPolicy is the active liveness policy. config.yaml sets it under `liveness:`; clients cannot change it.
type LivenessPolicy struct {
	Threshold, TurnDegrees, LookDegrees, CircleDegrees, FrontalDegrees          float64
	PositionTimeoutSeconds, ActionTimeoutSeconds, SameFaceThreshold             float64
	EyesClosed, EyesOpen, BlinkDrop, Smile, SmileNeutral                        float64
	MouthOpen, MouthClosed, MouthRise, OutsideToleranceSeconds                  float64
	MinFaceFill, MaxFaceFill, SessionSeconds, MinFrameIntervalMs, MinReactionMs float64
	ResultTtlSeconds, DeepfakeThreshold                                         float64
	Actions, HoldReadings, MaxFrames, MaxFrameBytes, MinFrameSide, MaxFrameSide int
	MaxRepeatedFrames, MaxSessions                                              int
	Challenges                                                                  []string
}

func defaultLivenessPolicy() LivenessPolicy {
	return LivenessPolicy{
		Threshold: 0.5, Actions: 3, Challenges: append([]string{}, livenessKinds...), TurnDegrees: 22, LookDegrees: 14,
		CircleDegrees: 12, FrontalDegrees: 12, PositionTimeoutSeconds: 20, ActionTimeoutSeconds: 8, SameFaceThreshold: 0.7,
		EyesClosed: 0.4, EyesOpen: 0.6, BlinkDrop: 0.3, Smile: 0.7, SmileNeutral: 0.4, MouthOpen: 0.35, MouthClosed: 0.3,
		MouthRise: 0.12, HoldReadings: 2, OutsideToleranceSeconds: 1.5, MinFaceFill: 0.55, MaxFaceFill: 1.05,
		SessionSeconds: 120, MaxFrames: 900, MinFrameIntervalMs: 60, MaxFrameBytes: 2 * 1024 * 1024, MinFrameSide: 240,
		MaxFrameSide: 1920, MinReactionMs: 250, MaxRepeatedFrames: 10, MaxSessions: 256, ResultTtlSeconds: 600,
		DeepfakeThreshold: 0.5,
	}
}

// readSection returns the flat `key: value` and `key: [a, b]` entries of one top-level section of a config.yaml.
func readSection(path, section string) map[string]any {
	values := map[string]any{}
	data, err := os.ReadFile(path)
	if err != nil {
		return values
	}
	current := ""
	for _, raw := range strings.Split(string(data), "\n") {
		line := strings.TrimRight(strings.SplitN(raw, " #", 2)[0], " \t\r")
		if strings.TrimSpace(line) == "" || strings.HasPrefix(strings.TrimSpace(line), "#") {
			continue
		}
		if !strings.HasPrefix(line, " ") {
			current = strings.TrimSpace(strings.SplitN(line, ":", 2)[0])
			continue
		}
		key, value, ok := strings.Cut(line, ":")
		if !ok || current != section {
			continue
		}
		value = strings.Trim(strings.TrimSpace(value), "\"'")
		if strings.HasPrefix(value, "[") && strings.HasSuffix(value, "]") {
			items := []string{}
			for _, item := range strings.Split(value[1:len(value)-1], ",") {
				if item = strings.Trim(strings.TrimSpace(item), "\"'"); item != "" {
					items = append(items, item)
				}
			}
			values[strings.TrimSpace(key)] = items
		} else {
			values[strings.TrimSpace(key)] = value
		}
	}
	return values
}

func livenessPolicyFrom(path string) (LivenessPolicy, error) {
	policy := defaultLivenessPolicy()
	values := readSection(path, "liveness")
	floats := map[string]*float64{
		"threshold": &policy.Threshold, "turnDegrees": &policy.TurnDegrees, "lookDegrees": &policy.LookDegrees,
		"circleDegrees": &policy.CircleDegrees, "frontalDegrees": &policy.FrontalDegrees,
		"positionTimeoutSeconds": &policy.PositionTimeoutSeconds, "actionTimeoutSeconds": &policy.ActionTimeoutSeconds,
		"sameFaceThreshold": &policy.SameFaceThreshold, "eyesClosed": &policy.EyesClosed, "eyesOpen": &policy.EyesOpen,
		"blinkDrop": &policy.BlinkDrop, "smile": &policy.Smile, "smileNeutral": &policy.SmileNeutral, "mouthOpen": &policy.MouthOpen,
		"mouthClosed": &policy.MouthClosed, "mouthRise": &policy.MouthRise, "outsideToleranceSeconds": &policy.OutsideToleranceSeconds,
		"minFaceFill": &policy.MinFaceFill, "maxFaceFill": &policy.MaxFaceFill, "sessionSeconds": &policy.SessionSeconds,
		"minFrameIntervalMs": &policy.MinFrameIntervalMs, "minReactionMs": &policy.MinReactionMs,
		"resultTtlSeconds": &policy.ResultTtlSeconds, "deepfakeThreshold": &policy.DeepfakeThreshold,
	}
	ints := map[string]*int{
		"actions": &policy.Actions, "holdReadings": &policy.HoldReadings, "maxFrames": &policy.MaxFrames,
		"maxFrameBytes": &policy.MaxFrameBytes, "minFrameSide": &policy.MinFrameSide, "maxFrameSide": &policy.MaxFrameSide,
		"maxRepeatedFrames": &policy.MaxRepeatedFrames, "maxSessions": &policy.MaxSessions,
	}
	for name, raw := range values {
		if name == "challenges" {
			list, ok := raw.([]string)
			if !ok {
				list = []string{fmt.Sprint(raw)}
			}
			chosen := []string{}
			for _, kind := range list {
				if contains(livenessKinds, kind) {
					chosen = append(chosen, kind)
				}
			}
			if len(chosen) > 0 {
				policy.Challenges = chosen
			}
			continue
		}
		target, isFloat := floats[name]
		integer, isInt := ints[name]
		if !isFloat && !isInt {
			continue
		}
		text, _ := raw.(string)
		number, err := strconv.ParseFloat(text, 64)
		if err != nil || math.IsNaN(number) || math.IsInf(number, 0) {
			return policy, fmt.Errorf("config.yaml liveness.%s must be a number", name)
		}
		if isFloat {
			*target = number
		} else {
			*integer = int(number)
		}
	}
	policy.Actions = max(1, min(policy.Actions, 6))
	return policy, nil
}

func (p *LivenessPolicy) public() map[string]any {
	return map[string]any{"actions": p.Actions, "challenges": p.Challenges, "threshold": p.Threshold, "turnDegrees": p.TurnDegrees,
		"lookDegrees": p.LookDegrees, "circleDegrees": p.CircleDegrees, "frontalDegrees": p.FrontalDegrees,
		"positionTimeoutSeconds": p.PositionTimeoutSeconds, "actionTimeoutSeconds": p.ActionTimeoutSeconds, "sameFaceThreshold": p.SameFaceThreshold}
}

// imageSize returns the format, width, and height of a JPEG or PNG, read from its header.
func imageSize(data []byte) (string, int, int, error) {
	if len(data) >= 24 && string(data[:8]) == "\x89PNG\r\n\x1a\n" && string(data[12:16]) == "IHDR" {
		return "png", int(binary.BigEndian.Uint32(data[16:20])), int(binary.BigEndian.Uint32(data[20:24])), nil
	}
	if len(data) > 2 && data[0] == 0xFF && data[1] == 0xD8 {
		index := 2
		for index+9 < len(data) {
			if data[index] != 0xFF {
				index++
				continue
			}
			marker := data[index+1]
			if marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7) || marker == 0xFF {
				if marker == 0xFF {
					index++
				} else {
					index += 2
				}
				continue
			}
			length := int(binary.BigEndian.Uint16(data[index+2 : index+4]))
			switch marker {
			case 0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF:
				return "jpeg", int(binary.BigEndian.Uint16(data[index+7 : index+9])), int(binary.BigEndian.Uint16(data[index+5 : index+7])), nil
			}
			index += 2 + length
		}
	}
	return "", 0, 0, livenessFail("invalid_frame", "A frame must be a JPEG or PNG image", false)
}

func contains(items []string, value string) bool {
	for _, item := range items {
		if item == value {
			return true
		}
	}
	return false
}

func randomBelow(n int) int {
	value, err := rand.Int(rand.Reader, big.NewInt(int64(n)))
	if err != nil {
		panic(err)
	}
	return int(value.Int64())
}

func randomToken() string {
	data := make([]byte, 24)
	if _, err := rand.Read(data); err != nil {
		panic(err)
	}
	return base64.RawURLEncoding.EncodeToString(data)
}

func clamp01(value float64) float64 { return math.Max(0, math.Min(1, value)) }

func roundTo(value float64, digits int) float64 {
	factor := math.Pow(10, float64(digits))
	return math.Round(value*factor) / factor
}

func safeEqual(a, b string) bool { return subtle.ConstantTimeCompare([]byte(a), []byte(b)) == 1 }

func asMap(value any) map[string]any {
	if m, ok := value.(map[string]any); ok {
		return m
	}
	return map[string]any{}
}

func asNumber(value any) (float64, bool) {
	switch v := value.(type) {
	case float64:
		return v, !math.IsNaN(v) && !math.IsInf(v, 0)
	case int:
		return float64(v), true
	case json.Number:
		f, err := v.Float64()
		return f, err == nil
	}
	return 0, false
}

type faceBox struct{ X, Y, Width, Height float64 }

type livenessSignals struct {
	Box                     faceBox
	Yaw                     *float64
	Pitch                   float64
	Eyes, SmileScore, Mouth *float64
}

func ptr(value float64) *float64 { return &value }

func signalsOf(result map[string]any) []livenessSignals {
	faces := []livenessSignals{}
	list, _ := result["faces"].([]any)
	for _, item := range list {
		face := asMap(item)
		boxValue, ok := face["boundingBox"].(map[string]any)
		if !ok {
			continue
		}
		x, _ := asNumber(boxValue["x"])
		y, _ := asNumber(boxValue["y"])
		w, _ := asNumber(boxValue["width"])
		h, _ := asNumber(boxValue["height"])
		pose := asMap(face["headPose"])
		if len(pose) == 0 {
			pose = asMap(asMap(face["quality"])["angles"])
		}
		signals := livenessSignals{Box: faceBox{x, y, w, h}}
		if yaw, ok := asNumber(pose["yaw"]); ok {
			signals.Yaw = ptr(yaw)
		}
		if pitch, ok := asNumber(pose["pitch"]); ok {
			signals.Pitch = pitch
		}
		closed := asMap(asMap(face["quality"])["eyesClosed"])
		sum, count := 0.0, 0
		for _, side := range []string{"left", "right"} {
			if value, ok := asNumber(closed[side]); ok {
				sum += value
				count++
			}
		}
		if count > 0 {
			signals.Eyes = ptr(1 - sum/float64(count))
		}
		if smile, ok := asNumber(asMap(asMap(face["attributes"])["smile"])["score"]); ok {
			signals.SmileScore = ptr(smile)
		}
		signals.Mouth = mouthOpenness(face)
		faces = append(faces, signals)
	}
	return faces
}

// mouthOpenness is the inner lip gap over the mouth width, from the server.29 or mobile.29 points 22 to 26.
func mouthOpenness(face map[string]any) *float64 {
	points, _ := asMap(face["landmarks"])["points"].([]any)
	if len(points) < 27 {
		return nil
	}
	point := func(i int) (float64, float64) {
		p := asMap(points[i])
		x, _ := asNumber(p["x"])
		y, _ := asNumber(p["y"])
		return x, y
	}
	lx, ly := point(22)
	rx, ry := point(23)
	ux, uy := point(25)
	bx, by := point(26)
	width := math.Hypot(rx-lx, ry-ly)
	if width < 1 {
		return nil
	}
	return ptr(math.Hypot(bx-ux, by-uy) / width)
}

// ovalGuide is the oval in frame shares: the same face-shaped guide used by the native apps.
func ovalGuide(width, height int) map[string]float64 {
	ovalHeight := math.Min(float64(height)*0.72, float64(width)*0.82/0.75)
	ovalWidth := ovalHeight * 0.75
	return map[string]float64{"centerX": 0.5, "centerY": roundTo((float64(height)*0.08+ovalHeight/2)/float64(height), 4), "radiusX": roundTo(ovalWidth/2/float64(width), 4), "radiusY": roundTo(ovalHeight/2/float64(height), 4)}
}

var livenessEpoch = time.Now()

func monotonic() float64 { return time.Since(livenessEpoch).Seconds() }

type savedFrame struct {
	data []byte
	yaw  float64
}

type livenessSession struct {
	policy                      *LivenessPolicy
	id, binding, frameToken     string
	created                     float64
	challenges                  []string
	phase, prompt               string
	index                       int
	armed                       bool
	failure                     *string
	actionProgress              float64
	outside                     bool
	held                        int
	phaseStarted, armedAt       float64
	outsideSince                *float64
	lastCenter                  *[2]float64
	lastFrameAt                 float64
	frames, repeats             int
	hashes                      map[[32]byte]bool
	width, height               int
	guide                       map[string]float64
	startFrame, endFrame        *savedFrame
	spotIndex                   int
	spotFrame                   []byte
	baselineEyes, baselineMouth *float64
	circle                      []int
	peak                        float64
	results                     []map[string]any
	trace                       []map[string]any
	face                        map[string]any
	mutex                       sync.Mutex
}

func newLivenessSession(policy *LivenessPolicy, capabilities map[string]bool, binding string) *livenessSession {
	s := &livenessSession{policy: policy, id: randomToken(), binding: binding, frameToken: randomToken(), created: monotonic(),
		phase: "positioning", prompt: "no_face", hashes: map[[32]byte]bool{}, results: []map[string]any{}, trace: []map[string]any{}}
	s.phaseStarted = s.created
	s.challenges = s.plan(capabilities)
	s.spotIndex = randomBelow(len(s.challenges))
	return s
}

func (s *livenessSession) plan(capabilities map[string]bool) []string {
	policy := s.policy
	kinds := []string{}
	for _, kind := range livenessKinds {
		if contains(policy.Challenges, kind) && capabilities[kind] {
			kinds = append(kinds, kind)
		}
	}
	if len(kinds) == 0 {
		kinds = []string{"turn"}
	}
	movement, expression := []string{}, []string{}
	for _, kind := range kinds {
		if livenessMovements[kind] {
			movement = append(movement, kind)
		} else {
			expression = append(expression, kind)
		}
	}
	drawn := []string{}
	if policy.Actions >= 2 && len(movement) > 0 && len(expression) > 0 {
		drawn = append(drawn, movement[randomBelow(len(movement))], expression[randomBelow(len(expression))])
	}
	for len(drawn) < policy.Actions {
		options := []string{}
		for _, kind := range kinds {
			if !contains(drawn, kind) {
				options = append(options, kind)
			}
		}
		if len(options) == 0 {
			options = kinds
		}
		drawn = append(drawn, options[randomBelow(len(options))])
	}
	for i := len(drawn) - 1; i > 0; i-- {
		j := randomBelow(i + 1)
		drawn[i], drawn[j] = drawn[j], drawn[i]
	}
	for i := 1; i < len(drawn); i++ {
		if drawn[i] != drawn[i-1] {
			continue
		}
		for k, kind := range drawn {
			if kind != drawn[i] && (k == 0 || drawn[k-1] != drawn[i]) {
				drawn[i], drawn[k] = drawn[k], drawn[i]
				break
			}
		}
	}
	left, up := randomBelow(2) == 0, randomBelow(2) == 0
	plan := []string{}
	for _, kind := range drawn {
		switch kind {
		case "turn":
			plan = append(plan, map[bool]string{true: "turn-left", false: "turn-right"}[left])
			left = !left
		case "look":
			plan = append(plan, map[bool]string{true: "look-up", false: "look-down"}[up])
			up = !up
		case "circle":
			plan = append(plan, map[bool]string{true: "circle-clockwise", false: "circle-counterclockwise"}[randomBelow(2) == 1])
		default:
			plan = append(plan, kind)
		}
	}
	return plan
}

func (s *livenessSession) challenge() string {
	if s.phase == "challenge" {
		return s.challenges[s.index]
	}
	return ""
}

func kindOf(challenge string) string { return strings.SplitN(challenge, "-", 2)[0] }

func (s *livenessSession) needs() map[string]bool {
	challenge := s.challenge()
	if challenge == "" || (!s.armed && livenessMovements[kindOf(challenge)]) {
		return map[string]bool{"pose": true}
	}
	need := map[string]string{"blink": "eyes", "smile": "smile", "mouth": "mouth"}[kindOf(challenge)]
	return map[string]bool{"pose": true, need: need != ""}
}

func (s *livenessSession) progress() float64 {
	steps := float64(len(s.challenges) + 1)
	switch s.phase {
	case "positioning":
		return 0
	case "challenge":
		return (float64(s.index) + s.actionProgress) / steps
	case "final":
		return float64(len(s.challenges)) / steps
	}
	return 1
}

func (s *livenessSession) closed() bool { return s.phase == "checking" || s.phase == "finished" }

// accept checks a frame before any analysis; it fails for frames that must not be measured.
func (s *livenessSession) accept(data []byte, now float64) error {
	policy := s.policy
	if s.frames >= policy.MaxFrames {
		s.fail("The session received too many frames.")
		return livenessFail("session_closed", *s.failure, false)
	}
	if s.lastFrameAt > 0 && (now-s.lastFrameAt)*1000 < policy.MinFrameIntervalMs {
		return livenessFail("rate_limited", "Frames are arriving too fast; wait for each response before sending the next frame.", true)
	}
	if len(data) > policy.MaxFrameBytes {
		return livenessFail("invalid_frame", fmt.Sprintf("A frame must be at most %d KB", policy.MaxFrameBytes/1024), false)
	}
	_, width, height, err := imageSize(data)
	if err != nil {
		return err
	}
	if min(width, height) < policy.MinFrameSide || max(width, height) > policy.MaxFrameSide {
		return livenessFail("invalid_frame", fmt.Sprintf("Frame sides must be between %d and %d pixels", policy.MinFrameSide, policy.MaxFrameSide), false)
	}
	if s.guide == nil {
		s.width, s.height, s.guide = width, height, ovalGuide(width, height)
	} else if s.width != width || s.height != height {
		s.fail("The camera changed during the session.")
		return livenessFail("session_closed", *s.failure, false)
	}
	digest := sha256.Sum256(data)
	if s.hashes[digest] {
		// A stalled camera repeats a frame now and then; a stream of repeats is a replayed or injected feed.
		s.repeats++
		if s.repeats >= policy.MaxRepeatedFrames {
			s.fail("The camera kept sending the same frame.")
			return livenessFail("session_closed", *s.failure, false)
		}
		return livenessFail("duplicate_frame", "This frame was already sent; send the next camera frame.", true)
	}
	s.hashes[digest] = true
	s.frames++
	s.lastFrameAt = now
	return nil
}

func (s *livenessSession) update(faces []livenessSignals, frame []byte, now float64) {
	policy := s.policy
	if s.failure != nil || s.closed() {
		return
	}
	s.face = nil
	elapsed := now - s.phaseStarted
	challenge := s.challenge()
	limit := policy.ActionTimeoutSeconds
	if strings.HasPrefix(challenge, "circle") {
		limit *= 1.6
	}
	if s.phase == "positioning" && elapsed > policy.PositionTimeoutSeconds {
		s.fail("Could not find a steady face inside the oval in time.")
		return
	}
	if s.phase != "positioning" && elapsed > limit {
		s.fail("The challenge was not completed in time.")
		return
	}
	if len(faces) != 1 {
		s.held = 0
		if s.phase != "positioning" && len(faces) > 1 {
			s.fail("A second face appeared during the challenge.")
			return
		}
		if s.phase != "positioning" {
			s.away(now)
			return
		}
		if len(faces) == 0 {
			s.prompt = "no_face"
		} else {
			s.prompt = "multiple_faces"
		}
		return
	}
	face := faces[0]
	width, height := float64(s.width), float64(s.height)
	guide := s.guide
	center := [2]float64{(face.Box.X + face.Box.Width/2) / width, (face.Box.Y + face.Box.Height/2) / height}
	offset := math.Hypot((center[0]-guide["centerX"])/guide["radiusX"], (center[1]-guide["centerY"])/guide["radiusY"])
	fill := face.Box.Width / width / (2 * guide["radiusX"])
	s.face = map[string]any{"box": map[string]float64{"x": roundTo(face.Box.X/width, 4), "y": roundTo(face.Box.Y/height, 4),
		"width": roundTo(face.Box.Width/width, 4), "height": roundTo(face.Box.Height/height, 4)}, "inOval": offset <= 0.6}
	if s.lastCenter != nil && s.phase != "positioning" && math.Hypot(center[0]-s.lastCenter[0], center[1]-s.lastCenter[1]) > 0.25 {
		s.fail("The face moved too fast or was replaced during the challenge.")
		return
	}
	s.lastCenter = &center
	reading := map[string]any{"t": math.Round((now - s.created) * 1000), "phase": s.phaseName(), "offset": roundTo(offset, 2), "fill": roundTo(fill, 2)}
	if face.Yaw != nil {
		reading["yaw"] = roundTo(*face.Yaw, 2)
	}
	reading["pitch"] = roundTo(face.Pitch, 2)
	for key, value := range map[string]*float64{"eyes": face.Eyes, "smile": face.SmileScore, "mouth": face.Mouth} {
		if value != nil {
			reading[key] = roundTo(*value, 2)
		}
	}
	s.trace = append(s.trace, reading)
	if len(s.trace) > 300 {
		s.trace = s.trace[len(s.trace)-300:]
	}

	if s.phase == "positioning" {
		if face.Yaw == nil {
			s.held, s.prompt = 0, "hold_still"
			return
		}
		switch {
		case fill < policy.MinFaceFill:
			s.prompt = "move_closer"
		case fill > policy.MaxFaceFill:
			s.prompt = "move_back"
		case offset > 0.3:
			s.prompt = "center"
		case !s.frontal(face):
			s.prompt = "look_straight"
		default:
			s.prompt = "hold_still"
		}
		if s.prompt != "hold_still" {
			s.held = 0
			return
		}
		s.keepFrontal(frame, face, true)
		s.held++
		if s.held >= policy.HoldReadings+1 {
			s.begin(0, now)
		}
		return
	}
	if offset > 0.6 || fill < policy.MinFaceFill*0.7 || fill > policy.MaxFaceFill*1.25 {
		s.away(now)
		return
	}
	s.outside, s.outsideSince = false, nil
	if s.phase == "challenge" {
		s.step(face, frame, now)
	} else if s.phase == "final" {
		if s.frontal(face) {
			s.keepFrontal(frame, face, false)
			s.held++
			s.prompt = "hold_still"
			if s.held >= policy.HoldReadings {
				s.advance("checking", now)
				s.prompt = "checking"
			}
		} else {
			s.held, s.prompt = 0, "look_straight"
		}
	}
}

func (s *livenessSession) step(face livenessSignals, frame []byte, now float64) {
	policy, challenge := s.policy, s.challenge()
	kind := kindOf(challenge)
	if !s.armed {
		if s.neutral(kind, face) {
			s.armed, s.held, s.armedAt = true, 0, now
			s.baselineEyes, s.baselineMouth = face.Eyes, face.Mouth
			s.prompt = challenge
		} else {
			s.held, s.prompt = 0, "relax"
		}
		return
	}
	s.prompt = challenge
	done := false
	switch {
	case kind == "turn" && face.Yaw != nil:
		degrees := *face.Yaw
		if challenge != "turn-left" {
			degrees = -degrees
		}
		s.actionProgress = clamp01(degrees / policy.TurnDegrees)
		s.peak = math.Max(s.peak, degrees)
		done = s.hold(degrees >= policy.TurnDegrees && math.Abs(face.Pitch) < policy.TurnDegrees)
	case kind == "look" && face.Yaw != nil:
		degrees := face.Pitch
		if challenge != "look-up" {
			degrees = -degrees
		}
		s.actionProgress = clamp01(degrees / policy.LookDegrees)
		s.peak = math.Max(s.peak, degrees)
		done = s.hold(degrees >= policy.LookDegrees && math.Abs(*face.Yaw) < policy.TurnDegrees)
	case kind == "circle" && face.Yaw != nil:
		done = s.circleStep(challenge == "circle-clockwise", face)
	case kind == "blink" && face.Eyes != nil:
		base := policy.EyesOpen
		if s.baselineEyes != nil && *s.baselineEyes != 0 {
			base = *s.baselineEyes
		}
		if *face.Eyes <= policy.EyesClosed || base-*face.Eyes >= policy.BlinkDrop {
			s.peak = math.Max(s.peak, 1-*face.Eyes)
			s.actionProgress = 0.6
		}
		done = s.actionProgress >= 0.6 && *face.Eyes >= math.Min(policy.EyesOpen, base-0.1)
	case kind == "smile" && face.SmileScore != nil:
		s.actionProgress = clamp01(*face.SmileScore / policy.Smile)
		s.peak = math.Max(s.peak, *face.SmileScore)
		done = s.hold(*face.SmileScore >= policy.Smile)
	case kind == "mouth" && face.Mouth != nil:
		baseline := 0.0
		if s.baselineMouth != nil {
			baseline = *s.baselineMouth
		}
		target := math.Max(policy.MouthOpen, baseline+policy.MouthRise)
		s.actionProgress = clamp01(*face.Mouth / target)
		s.peak = math.Max(s.peak, *face.Mouth)
		done = s.hold(*face.Mouth >= target)
	}
	if !done {
		return
	}
	if (now-s.armedAt)*1000 < policy.MinReactionMs {
		s.fail("The response came faster than a person can react.")
		return
	}
	if s.index == s.spotIndex {
		s.spotFrame = frame
	}
	s.results = append(s.results, map[string]any{"challenge": challenge, "durationMs": math.Round((now - s.phaseStarted) * 1000), "peak": roundTo(s.peak, 2)})
	if s.index+1 < len(s.challenges) {
		s.begin(s.index+1, now)
	} else {
		s.advance("final", now)
		s.prompt = "look_straight"
	}
}

func (s *livenessSession) neutral(kind string, face livenessSignals) bool {
	policy := s.policy
	switch {
	case livenessMovements[kind]:
		return s.frontal(face)
	case kind == "blink":
		return face.Eyes != nil && *face.Eyes >= policy.EyesOpen
	case kind == "smile":
		return face.SmileScore != nil && *face.SmileScore < policy.SmileNeutral
	}
	return face.Mouth != nil && *face.Mouth < policy.MouthClosed
}

func (s *livenessSession) frontal(face livenessSignals) bool {
	degrees := s.policy.FrontalDegrees
	return face.Yaw != nil && math.Abs(*face.Yaw) < degrees && math.Abs(face.Pitch) < degrees*1.6
}

func (s *livenessSession) circleStep(clockwise bool, face livenessSignals) bool {
	t, yaw, pitch := s.policy.CircleDegrees, *face.Yaw, face.Pitch
	var sector int
	switch {
	case yaw >= t && math.Abs(pitch) < t*1.5:
		sector = 0
	case pitch >= t*0.8 && math.Abs(yaw) < t*1.8:
		sector = 1
	case yaw <= -t && math.Abs(pitch) < t*1.5:
		sector = 2
	case pitch <= -t*0.8 && math.Abs(yaw) < t*1.8:
		sector = 3
	default:
		return false
	}
	step := 3
	if clockwise {
		step = 1
	}
	if len(s.circle) == 0 || sector == (s.circle[len(s.circle)-1]+step)%4 {
		s.circle = append(s.circle, sector)
	} else if sector != s.circle[len(s.circle)-1] {
		s.circle = []int{sector}
	}
	s.actionProgress = float64(max(0, len(s.circle)-1)) / 3
	return len(s.circle) >= 4
}

func (s *livenessSession) hold(condition bool) bool {
	if condition {
		s.held++
	} else {
		s.held = 0
	}
	return s.held >= s.policy.HoldReadings
}

func (s *livenessSession) away(now float64) {
	if s.outsideSince == nil {
		s.outsideSince = ptr(now)
	}
	s.outside, s.held, s.prompt = true, 0, "keep_in_oval"
	if now-*s.outsideSince > s.policy.OutsideToleranceSeconds {
		s.fail("The face left the oval during the challenge.")
	}
}

func (s *livenessSession) begin(index int, now float64) {
	s.index, s.armed, s.circle, s.peak, s.actionProgress = index, false, nil, 0, 0
	s.advance("challenge", now)
	s.prompt = "relax"
}

func (s *livenessSession) advance(phase string, now float64) {
	s.phase, s.held, s.phaseStarted = phase, 0, now
}

func (s *livenessSession) keepFrontal(frame []byte, face livenessSignals, start bool) {
	yaw := 0.0
	if face.Yaw != nil {
		yaw = math.Abs(*face.Yaw)
	}
	slot := &s.endFrame
	if start {
		slot = &s.startFrame
	}
	if *slot == nil || yaw < (*slot).yaw {
		*slot = &savedFrame{frame, yaw}
	}
}

func (s *livenessSession) fail(reason string) {
	if s.failure == nil {
		s.failure = &reason
	}
	s.phase, s.prompt = "finished", "failed"
}

func (s *livenessSession) phaseName() string {
	if s.phase == "challenge" {
		name := fmt.Sprintf("%d-%s", s.index+1, s.challenge())
		if !s.armed {
			name += "-neutral"
		}
		return name
	}
	return s.phase
}

func (s *livenessSession) state() map[string]any {
	challenge := s.challenge()
	var frameToken, challengeInfo, guide, face, failure any
	if !s.closed() {
		frameToken = s.frameToken
	}
	if challenge != "" {
		challengeInfo = map[string]any{"index": s.index, "count": len(s.challenges), "id": challenge, "kind": kindOf(challenge), "armed": s.armed}
	}
	if s.guide != nil {
		guide = s.guide
	}
	if s.face != nil {
		face = s.face
	}
	if s.failure != nil {
		failure = *s.failure
	}
	return map[string]any{
		"sessionId": s.id, "frameToken": frameToken, "phase": s.phase,
		"prompt":    map[string]any{"code": s.prompt, "text": livenessPrompts[s.prompt]},
		"challenge": challengeInfo, "completed": len(s.results), "count": len(s.challenges),
		"progress": roundTo(s.progress(), 3), "actionProgress": roundTo(s.actionProgress, 3), "outside": s.outside,
		"guide": guide, "face": face, "failure": failure, "readyToFinish": s.closed(),
		"expiresInSeconds": max(0, math.Round(s.policy.SessionSeconds-(monotonic()-s.created))),
	}
}

func scoreOf(response map[string]any) (float64, bool) {
	score := asMap(response["result"])["score"]
	if m, ok := score.(map[string]any); ok {
		score = m["value"]
	}
	return asNumber(score)
}

// LivenessRunner executes one SDK request and returns the decoded response.
type LivenessRunner func(pipeline string, request map[string]any, parts map[string][]byte) map[string]any

// LivenessService runs active liveness sessions for one product.
type LivenessService struct {
	run          LivenessRunner
	Policy       LivenessPolicy
	capabilities map[string]bool
	deepfake     bool
	sameFace     bool
	secret       []byte
	sessions     map[string]*livenessSession
	consumed     map[string]float64
	mutex        sync.Mutex
}

// NewLivenessService reads the policy and signing secret from config.yaml; modelFiles decide the challenges offered.
func NewLivenessService(run LivenessRunner, modelFiles []string, configPath string) (*LivenessService, error) {
	policy, err := livenessPolicyFrom(configPath)
	if err != nil {
		return nil, err
	}
	models := strings.Join(modelFiles, " ")
	service := &LivenessService{run: run, Policy: policy, capabilities: map[string]bool{"turn": true, "look": true, "circle": true},
		sessions: map[string]*livenessSession{}, consumed: map[string]float64{}}
	service.capabilities["blink"] = strings.Contains(models, "quality-s5")
	service.capabilities["smile"] = strings.Contains(models, "attributes-s7")
	service.capabilities["mouth"] = strings.Contains(models, "landmarks/")
	service.deepfake = strings.Contains(models, "deepfake/")
	service.sameFace = strings.Contains(models, "recognition/")
	secret := os.Getenv("IDENTIXIA_LIVENESS_SECRET")
	if secret == "" {
		secret, _ = readSection(configPath, "liveness")["secret"].(string)
	}
	if secret != "" {
		if len(secret) < 32 {
			return nil, fmt.Errorf("the liveness signing secret must be at least 32 characters")
		}
		service.secret = []byte(secret)
	} else {
		service.secret = make([]byte, 32)
		if _, err := rand.Read(service.secret); err != nil {
			return nil, err
		}
	}
	return service, nil
}

// LivenessBinding identifies the caller a session is bound to.
func LivenessBinding(address, userAgent, authorization string) string {
	sum := sha256.Sum256([]byte(address + "|" + userAgent + "|" + authorization))
	return hex.EncodeToString(sum[:])
}

// Handle answers one liveness request; binding identifies the caller.
func (l *LivenessService) Handle(request map[string]any, binding string) map[string]any {
	operation, _ := request["operation"].(string)
	input, options := asMap(request["input"]), asMap(request["options"])
	var result map[string]any
	var err error
	switch operation {
	case "startLivenessChallenge":
		result, err = l.start(binding)
	case "submitLivenessFrame":
		result, err = l.submit(input, binding)
	case "finishLivenessChallenge":
		result, err = l.finish(input, options, binding)
	default:
		result, err = l.verify(input, options)
	}
	if err != nil {
		failure, ok := err.(*LivenessError)
		if !ok {
			failure = livenessFail("internal", err.Error(), false)
		}
		return map[string]any{"schema": "ix.face/1", "operation": operation, "metadata": map[string]any{"status": -1, "state": "error"}, "result": nil,
			"error": map[string]any{"code": failure.Code, "message": failure.Message, "retryable": failure.Retryable}}
	}
	return map[string]any{"schema": "ix.face/1", "operation": operation, "metadata": map[string]any{"status": 0, "state": "completed"}, "result": result, "error": nil}
}

func (l *LivenessService) start(binding string) (map[string]any, error) {
	l.mutex.Lock()
	l.expire()
	if len(l.sessions) >= l.Policy.MaxSessions {
		l.mutex.Unlock()
		return nil, livenessFail("busy", "Too many liveness sessions are running; try again shortly.", true)
	}
	session := newLivenessSession(&l.Policy, l.capabilities, binding)
	l.sessions[session.id] = session
	l.mutex.Unlock()
	state := session.state()
	state["guide"] = ovalGuide(640, 480)
	state["frame"] = map[string]any{"format": "jpeg", "minSide": l.Policy.MinFrameSide, "maxSide": l.Policy.MaxFrameSide,
		"maxBytes": l.Policy.MaxFrameBytes, "minIntervalMs": l.Policy.MinFrameIntervalMs, "recommendedWidth": 640}
	state["policy"] = l.Policy.public()
	return state, nil
}

func (l *LivenessService) submit(data map[string]any, binding string) (map[string]any, error) {
	session, err := l.session(data["sessionId"], binding)
	if err != nil {
		return nil, err
	}
	encoded, _ := asMap(data["frame"])["base64"].(string)
	if encoded == "" {
		return nil, livenessFail("invalid_frame", "input.frame.base64 must hold a JPEG or PNG frame", false)
	}
	if len(encoded) > l.Policy.MaxFrameBytes*4/3+4 {
		return nil, livenessFail("invalid_frame", fmt.Sprintf("A frame must be at most %d KB", l.Policy.MaxFrameBytes/1024), false)
	}
	image, decodeErr := base64.StdEncoding.Strict().DecodeString(encoded)
	if decodeErr != nil {
		return nil, livenessFail("invalid_frame", "input.frame.base64 is not valid base64", false)
	}
	if !session.mutex.TryLock() {
		return nil, livenessFail("rate_limited", "Wait for each response before sending the next frame.", true)
	}
	defer session.mutex.Unlock()
	token, _ := data["frameToken"].(string)
	if !safeEqual(token, session.frameToken) {
		session.fail("A frame arrived out of order or was replayed.")
		return nil, livenessFail("session_closed", *session.failure, false)
	}
	if session.closed() {
		message := "Every challenge is done; finish the session."
		if session.failure != nil {
			message = *session.failure
		}
		return nil, livenessFail("session_closed", message, false)
	}
	now := monotonic()
	if now-session.created > l.Policy.SessionSeconds {
		session.fail("The session expired.")
		return nil, livenessFail("session_closed", *session.failure, false)
	}
	if err := session.accept(image, now); err != nil {
		return nil, err
	}
	faces, err := l.measure(image, session.needs())
	if err != nil {
		return nil, err
	}
	session.update(faces, image, now)
	session.frameToken = randomToken()
	return session.state(), nil
}

func (l *LivenessService) finish(data, options map[string]any, binding string) (map[string]any, error) {
	session, err := l.session(data["sessionId"], binding)
	if err != nil {
		return nil, err
	}
	session.mutex.Lock()
	defer session.mutex.Unlock()
	l.mutex.Lock()
	delete(l.sessions, session.id)
	l.mutex.Unlock()
	if cancel, _ := options["cancel"].(bool); cancel {
		reason, _ := options["reason"].(string)
		if reason == "" {
			reason = "Cancelled by the user."
		}
		if runes := []rune(reason); len(runes) > 200 {
			reason = string(runes[:200])
		}
		session.fail(reason)
	} else if !session.closed() {
		session.fail("The session was finished before every challenge was done.")
	}
	policy := &l.Policy
	checks := map[string]any{}
	scores := []float64{}
	passive := []float64{}
	var deepfake *float64
	image := map[string]any{"media": map[string]any{"image": map[string]any{"part": "photo"}}}
	if session.failure == nil {
		frames := [][]byte{}
		if session.startFrame != nil {
			frames = append(frames, session.startFrame.data)
		}
		if session.spotFrame != nil {
			frames = append(frames, session.spotFrame)
		}
		if session.endFrame != nil {
			frames = append(frames, session.endFrame.data)
		}
		for _, frame := range frames {
			score, ok := scoreOf(l.run("face.liveness.v1", map[string]any{"operation": "detectPresentationAttack", "input": image,
				"options": map[string]any{"policy": "liveness.passive.v1", "faceSelection": "largest"}}, map[string][]byte{"photo": frame}))
			if !ok {
				session.fail("The passive liveness check could not measure a frame.")
				break
			}
			passive = append(passive, roundTo(score, 4))
			scores = append(scores, score)
		}
		checks["passive"] = map[string]any{"frames": len(frames), "scores": passive, "threshold": policy.Threshold}
		if session.failure == nil && l.deepfake && session.endFrame != nil {
			score, ok := scoreOf(l.run("face.liveness.v1", map[string]any{"operation": "detectDeepfake", "input": image, "options": map[string]any{"captureSource": "camera"}},
				map[string][]byte{"photo": session.endFrame.data}))
			entry := map[string]any{"score": nil, "threshold": policy.DeepfakeThreshold}
			if ok {
				deepfake = ptr(roundTo(score, 4))
				entry["score"] = *deepfake
			}
			checks["deepfake"] = entry
		}
		if session.failure == nil && l.sameFace && session.startFrame != nil && session.endFrame != nil {
			response := l.run("face.identity.method3.v1", map[string]any{"operation": "compareFaces", "input": map[string]any{
				"probe": map[string]any{"image": map[string]any{"part": "photo"}}, "reference": map[string]any{"image": map[string]any{"part": "portrait"}}}},
				map[string][]byte{"photo": session.startFrame.data, "portrait": session.endFrame.data})
			similarity, ok := asNumber(asMap(asMap(response["result"])["similarityScore"])["value"])
			entry := map[string]any{"similarity": nil, "threshold": policy.SameFaceThreshold}
			if ok {
				entry["similarity"] = similarity
			}
			checks["sameFace"] = entry
			if !ok || similarity < policy.SameFaceThreshold {
				session.fail("The face at the end of the challenge is not the face at the start.")
			}
		}
	}
	spoof := false
	if session.failure == nil {
		spoof = len(passive) == 0 || (deepfake != nil && *deepfake > policy.DeepfakeThreshold)
		for _, score := range passive {
			spoof = spoof || score < policy.Threshold
		}
	}
	status, reason := "live", "Every challenge and the passive liveness check passed."
	if session.failure != nil {
		status, reason = "failed", *session.failure
	} else if spoof {
		status, reason = "spoof", "The passive liveness check found signs of a presentation attack."
	}
	var score any
	if len(scores) > 0 {
		lowest := scores[0]
		for _, value := range scores {
			lowest = math.Min(lowest, value)
		}
		score = roundTo(lowest, 4)
	}
	issued := time.Now().Unix()
	claims := map[string]any{"v": 1, "iss": "identixia", "typ": "liveness", "sid": session.id, "status": status, "live": status == "live",
		"score": score, "challenges": session.challenges, "completed": len(session.results), "iat": issued, "exp": issued + int64(policy.ResultTtlSeconds)}
	token, err := l.sign(claims)
	if err != nil {
		return nil, err
	}
	trace := session.trace
	if len(trace) > 120 {
		trace = trace[len(trace)-120:]
	}
	result := map[string]any{"sessionId": session.id, "status": status, "live": status == "live", "reason": reason, "score": score,
		"token": token, "expiresAt": claims["exp"], "checks": checks,
		"report": map[string]any{"durationMs": math.Round((monotonic() - session.created) * 1000), "challenges": session.challenges,
			"completed": session.results, "frames": session.frames, "policy": policy.public(), "trace": trace}}
	if selfie, _ := options["returnSelfie"].(bool); selfie && status == "live" && session.endFrame != nil {
		format, _, _, _ := imageSize(session.endFrame.data)
		result["selfie"] = map[string]any{"base64": base64.StdEncoding.EncodeToString(session.endFrame.data), "format": format}
	}
	return result, nil
}

func (l *LivenessService) verify(data, options map[string]any) (map[string]any, error) {
	token, ok := data["token"].(string)
	if !ok {
		return nil, livenessFail("argument", "input.token must be a liveness result token", false)
	}
	parts := strings.Split(token, ".")
	if len(parts) != 3 || parts[0] != livenessTokenPrefix {
		return map[string]any{"valid": false, "reason": "malformed"}, nil
	}
	signature, err1 := base64.RawURLEncoding.DecodeString(parts[2])
	body, err2 := base64.RawURLEncoding.DecodeString(parts[1])
	if err1 != nil || err2 != nil {
		return map[string]any{"valid": false, "reason": "malformed"}, nil
	}
	mac := hmac.New(sha256.New, l.secret)
	mac.Write([]byte(parts[0] + "." + parts[1]))
	if !hmac.Equal(signature, mac.Sum(nil)) {
		return map[string]any{"valid": false, "reason": "signature"}, nil
	}
	var claims map[string]any
	if json.Unmarshal(body, &claims) != nil {
		return map[string]any{"valid": false, "reason": "malformed"}, nil
	}
	expires, _ := asNumber(claims["exp"])
	now := float64(time.Now().UnixNano()) / 1e9
	if expires < now {
		return map[string]any{"valid": false, "reason": "expired", "claims": claims}, nil
	}
	sid, _ := claims["sid"].(string)
	l.mutex.Lock()
	defer l.mutex.Unlock()
	for id, until := range l.consumed {
		if until < now {
			delete(l.consumed, id)
		}
	}
	if _, used := l.consumed[sid]; used {
		return map[string]any{"valid": false, "reason": "consumed", "claims": claims}, nil
	}
	if consume, _ := options["consume"].(bool); consume {
		l.consumed[sid] = expires
	}
	return map[string]any{"valid": true, "claims": claims}, nil
}

func (l *LivenessService) session(value any, binding string) (*livenessSession, error) {
	id, ok := value.(string)
	if !ok {
		return nil, livenessFail("argument", "input.sessionId is required", false)
	}
	l.mutex.Lock()
	l.expire()
	session := l.sessions[id]
	l.mutex.Unlock()
	if session == nil || !safeEqual(session.binding, binding) {
		return nil, livenessFail("session_not_found", "The liveness session does not exist or has expired", false)
	}
	return session, nil
}

func (l *LivenessService) expire() {
	now := monotonic()
	for id, session := range l.sessions {
		if now-session.created > l.Policy.SessionSeconds+30 {
			delete(l.sessions, id)
		}
	}
}

func (l *LivenessService) measure(image []byte, needs map[string]bool) ([]livenessSignals, error) {
	fields := []string{"faces.boundingBox", "faces.headPose"}
	if needs["eyes"] {
		fields = append(fields, "faces.quality.eyesClosed")
	}
	if needs["smile"] {
		fields = append(fields, "faces.attributes.smile")
	}
	if needs["mouth"] {
		fields = append(fields, "faces.landmarks")
	}
	response := l.run("face.analyze.v1", map[string]any{"operation": "analyzeFaces", "input": map[string]any{"media": map[string]any{"image": map[string]any{"part": "photo"}}},
		"options": map[string]any{"maxFaces": 3}, "fields": fields}, map[string][]byte{"photo": image})
	if failure, ok := response["error"].(map[string]any); ok {
		code, _ := failure["code"].(string)
		if code == "no_face" || code == "face_not_found" {
			return nil, nil
		}
		message, _ := failure["message"].(string)
		if message == "" {
			message = "The frame could not be analyzed"
		}
		return nil, livenessFail("analysis_failed", message, true)
	}
	return signalsOf(asMap(response["result"])), nil
}

func (l *LivenessService) sign(claims map[string]any) (string, error) {
	data, err := json.Marshal(claims)
	if err != nil {
		return "", err
	}
	body := base64.RawURLEncoding.EncodeToString(data)
	mac := hmac.New(sha256.New, l.secret)
	mac.Write([]byte(livenessTokenPrefix + "." + body))
	return livenessTokenPrefix + "." + body + "." + base64.RawURLEncoding.EncodeToString(mac.Sum(nil)), nil
}
