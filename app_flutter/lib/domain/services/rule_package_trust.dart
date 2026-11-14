import 'rule_package_signature.dart';

// Official rule package signing keys. Production keys are provisioned at
// deployment; until then no official package verifies.
const trustedRuleSigningKeys = <RuleSigningKey>[
  RuleSigningKey(
    keyId: 'ed25519:4707a931a2d44aa9',
    publicKey: 'IsoZOvrIIP8t8dDRDHFPmwoAE3junzVES56lZebVtWQ=',
  ),
];

// Revocation only adds: a server-supplied list is merged, never replaces this.
const revokedRuleSigningKeyIds = <String>{};
