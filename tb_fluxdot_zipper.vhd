library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity tb_fluxdot_zipper is
end tb_fluxdot_zipper;

architecture Sim of tb_fluxdot_zipper is
    signal clk          : STD_LOGIC := '0';
    signal rst          : STD_LOGIC := '1';
    signal pause_in     : STD_LOGIC := '0';
    signal lane0_in     : STD_LOGIC_VECTOR(9 downto 0) := (others => '0');
    signal lane1_in     : STD_LOGIC_VECTOR(9 downto 0) := (others => '0');
    signal lane2_in     : STD_LOGIC_VECTOR(9 downto 0) := (others => '0');
    signal lane3_in     : STD_LOGIC_VECTOR(9 downto 0) := (others => '0');
    signal zipped_data  : STD_LOGIC_VECTOR(31 downto 0);
    signal valid_bytes  : STD_LOGIC_VECTOR(2 downto 0);
    signal skid_active  : STD_LOGIC;
    signal overflow_err : STD_LOGIC;
    signal timeout_err  : STD_LOGIC;
    signal fault_out    : STD_LOGIC;

    constant CLK_PERIOD : time := 2 ns; -- 500 MHz
begin

    UUT: entity work.fluxdot_zipper_4lane
        generic map (
            TIMEOUT_CYCLES => 4 -- Alarm als processor langer dan 4 klokslagen (8 ns) hangt
        )
        port map (
            clk => clk, rst => rst, pause_in => pause_in,
            lane0_in => lane0_in, lane1_in => lane1_in,
            lane2_in => lane2_in, lane3_in => lane3_in,
            zipped_data => zipped_data, valid_bytes => valid_bytes,
            skid_active => skid_active, overflow_err => overflow_err,
            timeout_err => timeout_err, fault_out => fault_out
        );

    clk <= not clk after CLK_PERIOD / 2;

    process
    begin
        wait for 10 ns;
        rst <= '0';

        -- Test 1: Normaal ritsen + BAD_DOT negeren -> 41420000 (2 bytes)
        lane0_in <= "01" & x"41";
        lane1_in <= "00" & x"FF"; -- Slapend
        lane2_in <= "11" & x"EE"; -- BAD_DOT
        lane3_in <= "01" & x"42";
        wait for CLK_PERIOD;

        -- Test 2: Korte pauze (1 klokslag) -> Skid-Buffer vangt 11223300 op, Timer reset netjes
        pause_in <= '1';
        lane0_in <= "01" & x"11";
        lane1_in <= "01" & x"22";
        lane2_in <= "00" & x"00";
        lane3_in <= "01" & x"33";
        wait for CLK_PERIOD;

        -- Test 3: Pauze los -> Skid-Buffer leegt 11223300, geen fouten!
        pause_in <= '0';
        lane0_in <= (others => '0');
        lane1_in <= (others => '0');
        lane2_in <= (others => '0');
        lane3_in <= (others => '0');
        wait for CLK_PERIOD * 2;

        -- Test 4: Processor loopt vast! pause_in blijft 5 klokslagen hoog (zonder nieuwe data)
        -- Verwacht: Na 4 klokslagen springen timeout_err én fault_out op '1'!
        pause_in <= '1';
        wait for CLK_PERIOD * 6;

        wait;
    end process;

end Sim;
