# tflint: regras do ruleset "terraform" (embutido no tflint, não precisa de --init).
plugin "terraform" {
  enabled = true
  preset  = "recommended"
}
