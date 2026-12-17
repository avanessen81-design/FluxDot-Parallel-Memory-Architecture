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

    constant CLK_PERIOD : time := 2 ns; -- 500 MHz
begin

    UUT: entity work.fluxdot_zipper_4lane
        port map (
            clk => clk, rst => rst, pause_in => pause_in,
            lane0_in => lane0_in, lane1_in => lane1_in,
            lane2_in => lane2_in, lane3_in => lane3_in,
            zipped_data => zipped_data, valid_bytes => valid_bytes,
            skid_active => skid_active, overflow_err => overflow_err
        );

    clk <= not clk after CLK_PERIOD / 2;

    process
    begin
        wait for 10 ns;
        rst <= '0';

        -- Test 1: Normaal ritsen + BAD_DOT test!
        -- Spoor 0 = Actief ("A"=41), Spoor 1 = Slapend, Spoor 2 = BAD_DOT ('1'&'1'&EE), Spoor 3 = Actief ("B"=42)
        -- Verwacht: Spoor 1 en Spoor 2 (BAD_DOT) worden overgeslagen -> zipped_data = 41420000 (2 bytes)
        lane0_in <= "01" & x"41"; -- Goed & Actief
        lane1_in <= "00" & x"FF"; -- Slapend
        lane2_in <= "11" & x"EE"; -- BAD_DOT = '1'! Moet genegeerd worden!
        lane3_in <= "01" & x"42"; -- Goed & Actief
        wait for CLK_PERIOD;

        -- Test 2: CPU trekt aan [PAUSE] ('1'), maar er komt nog 1 pakketje (11, 22, 33) doorheen
        -- Verwacht: skid_active wordt '1', uitgang blijft op 41420000, overflow_err blijft '0'
        pause_in <= '1';
        lane0_in <= "01" & x"11";
        lane1_in <= "01" & x"22";
        lane2_in <= "00" & x"00";
        lane3_in <= "01" & x"33";
        wait for CLK_PERIOD;

        -- Test 3: [PAUSE] weer loslaten -> Skid-Buffer leegt eerst netjes 11223300!
        pause_in <= '0';
        lane0_in <= (others => '0');
        lane1_in <= (others => '0');
        lane2_in <= (others => '0');
        lane3_in <= (others => '0');
        wait for CLK_PERIOD * 2;

        -- Test 4: Crash-test! [PAUSE] blijft aan terwijl 2 pakketten achter elkaar binnenstormen
        -- Verwacht: Bij het 2e pakket schiet overflow_err naar '1' (Crash-bit voor Trident!)
        pause_in <= '1';
        lane0_in <= "01" & x"AA";
        lane1_in <= "01" & x"BB";
        wait for CLK_PERIOD * 2;

        wait;
    end process;

end Sim;
