`default_nettype none

module rv32i_rom (
    input  wire [9:0]  addr,
    output reg  [31:0] rom_data
);

    always @(*) begin
        case (addr)
        10'd0: rom_data = 32'h00500093;
        10'd1: rom_data = 32'h00a00113;
        10'd2: rom_data = 32'h002081b3;
        10'd3: rom_data = 32'h40110233;
        10'd4: rom_data = 32'h0020f2b3;
        10'd5: rom_data = 32'h0020e333;
        10'd6: rom_data = 32'h0020c3b3;
        10'd7: rom_data = 32'h0020a433;
        10'd8: rom_data = 32'h0640a493;
        10'd9: rom_data = 32'h00209513;
        10'd10: rom_data = 32'h00115593;
        10'd11: rom_data = 32'h12345637;
        10'd12: rom_data = 32'h00000697;
        10'd13: rom_data = 32'h20302023;
        10'd14: rom_data = 32'h20002703;
        10'd15: rom_data = 32'h20100423;
        10'd16: rom_data = 32'h20804783;
        10'd17: rom_data = 32'h20201623;
        10'd18: rom_data = 32'h20c05803;
        10'd19: rom_data = 32'h00108463;
        10'd20: rom_data = 32'h3e700893;
        10'd21: rom_data = 32'h06f00893;
        10'd22: rom_data = 32'h00209463;
        10'd23: rom_data = 32'h37800913;
        10'd24: rom_data = 32'h0de00913;
        10'd25: rom_data = 32'h00208463;
        10'd26: rom_data = 32'h14d00993;
        10'd27: rom_data = 32'h00100e13;
        10'd28: rom_data = 32'hfff00d13;
        10'd29: rom_data = 32'h21a00823;
        10'd30: rom_data = 32'h21000d83;
        10'd31: rom_data = 32'h00800a6f;
        10'd32: rom_data = 32'h00c0006f;
        10'd33: rom_data = 32'h00109c93;
        10'd34: rom_data = 32'h000a0067;
        10'd35: rom_data = 32'h1c800c13;
        10'd36: rom_data = 32'h0020c463;
        10'd37: rom_data = 32'h00100e93;
        10'd38: rom_data = 32'h06300e93;
        10'd39: rom_data = 32'h00115463;
        10'd40: rom_data = 32'h00100f13;
        10'd41: rom_data = 32'h04d00f13;
        10'd42: rom_data = 32'h01118fb3;
        10'd43: rom_data = 32'h3ff02e23;
        10'd44: rom_data = 32'h00100073;
        default: rom_data = 32'h00000013;
        endcase
    end

endmodule
