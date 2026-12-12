// Even parity over each instruction word: generated when the word is loaded,
// checked when it is fetched. Detects any odd number of flipped bits.
module instruction_protection (
  input  logic [31:0] load_instr,
  output logic [32:0] load_word,
  input  logic [32:0] fetch_word,
  output logic [31:0] fetch_instr,
  output logic        parity_error
);
  assign load_word    = {^load_instr, load_instr};
  assign fetch_instr  = fetch_word[31:0];
  assign parity_error = ^fetch_word;
endmodule
