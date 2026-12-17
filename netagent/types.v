module netagent

// Registry is an operator-owned snapshot. A contract ID is model@version.
pub struct Registry {
pub:
	schema    int
	policy    Policy
	intents   []Intent
	contracts []Contract
	routes    []Route
	devices   []Device
}

pub struct Policy {
pub:
	min_probability f64
	min_margin      f64
	unknown_weight  f64
	denied          []string
}

pub struct Intent {
pub:
	id   string
	kind string
	port bool
}

pub struct Contract {
pub:
	id       string
	bindings []Binding
}

pub struct Binding {
pub:
	intent   string
	protocol string
	pattern  string
	codec    string
}

pub struct Route {
pub:
	from  string
	to    string
	allow []string
}

pub struct Device {
pub:
	id        string
	contract  string
	enabled   bool
	prior     f64
	protocols []string
	allow     []string
	ports     []Port
}

pub struct Port {
pub:
	logical string
	cli     string
	api     string
	snmp    string
}

// Wire describes one application-level management read. No auth or host fields.
pub struct Wire {
pub:
	protocol  string
	command   string @[omitempty]
	method    string @[omitempty]
	path      string @[omitempty]
	operation string @[omitempty]
	oid       string @[omitempty]
}

pub struct Request {
pub:
	source  string
	targets []string
	to      string = 'auto'
	request Wire
}

struct Match {
	binding Binding
	port    string
	quality f64
}

pub struct Plan {
pub:
	source          string
	source_contract string
	target          string
	target_contract string
	intent          string
	port            string
	outbound        Wire
	source_codec    string
	target_codec    string
}

pub struct Candidate {
pub:
	target      string
	contract    string
	intent      string
	port        string
	protocol    string
	quality     f64
	prior       f64
	probability f64
	reason      string
}

pub struct Decision {
pub:
	decision            string
	reason              string
	probability         f64
	margin              f64
	unknown_probability f64
	candidates          []Candidate
	plan                ?Plan
	registry_hash       string
	policy_hash         string
	memory_hash         string @[omitempty]
	resolution          string @[omitempty]
	raw_probability     f64
	review_count        int
}
